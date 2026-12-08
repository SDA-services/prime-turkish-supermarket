// Reads and writes simple Excel files (.xlsx) and CSV in the browser, without
// any library: an .xlsx file is a ZIP archive of XML files. Only what the
// product import needs: the first sheet, texts and numbers.
(() => {
  'use strict';

  // ------------------------------------------------------------- ZIP reading
  const u16 = (b, o) => b[o] | (b[o + 1] << 8);
  const u32 = (b, o) => (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) >>> 0;

  async function inflate(bytes) {
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
    return new Uint8Array(await new Response(stream).arrayBuffer());
  }

  /** Map of file name to a function that returns its bytes. */
  function unzip(buffer) {
    const b = new Uint8Array(buffer);
    let end = -1;
    for (let i = b.length - 22; i >= Math.max(0, b.length - 65_557); i -= 1) {
      if (u32(b, i) === 0x06054b50) { end = i; break; }
    }
    if (end < 0) throw new Error('This is not an Excel (.xlsx) file.');
    const count = u16(b, end + 10);
    let p = u32(b, end + 16);
    const files = new Map();
    const decoder = new TextDecoder();
    for (let i = 0; i < count; i += 1) {
      if (u32(b, p) !== 0x02014b50) throw new Error('The Excel file is damaged.');
      const method = u16(b, p + 10);
      const size = u32(b, p + 20);
      const nameLength = u16(b, p + 28);
      const extraLength = u16(b, p + 30);
      const commentLength = u16(b, p + 32);
      const offset = u32(b, p + 42);
      const name = decoder.decode(b.subarray(p + 46, p + 46 + nameLength));
      files.set(name, async () => {
        const start = offset + 30 + u16(b, offset + 26) + u16(b, offset + 28);
        const data = b.subarray(start, start + size);
        if (method === 0) return data;
        if (method === 8) return inflate(data);
        throw new Error('This Excel file uses an unknown compression.');
      });
      p += 46 + nameLength + extraLength + commentLength;
    }
    return files;
  }

  // ------------------------------------------------------------- xlsx reading
  const xml = (text) => new DOMParser().parseFromString(text, 'application/xml');
  const byTag = (node, tag) => [...node.getElementsByTagNameNS('*', tag)];
  const columnIndex = (ref) => [...ref.replace(/\d+$/, '')].reduce((n, c) => n * 26 + c.charCodeAt(0) - 64, 0) - 1;

  async function readXlsx(buffer) {
    const files = unzip(buffer);
    const text = async (name) => (files.has(name) ? new TextDecoder().decode(await files.get(name)()) : null);
    // The first sheet of the workbook.
    let sheetPath = 'xl/worksheets/sheet1.xml';
    const workbook = await text('xl/workbook.xml');
    const rels = await text('xl/_rels/workbook.xml.rels');
    if (workbook && rels) {
      const first = byTag(xml(workbook), 'sheet')[0];
      const rid = first?.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'id') || first?.getAttribute('r:id');
      const target = byTag(xml(rels), 'Relationship').find((r) => r.getAttribute('Id') === rid)?.getAttribute('Target');
      if (target) sheetPath = target.startsWith('/') ? target.slice(1) : `xl/${target.replace(/^\.\//, '')}`;
    }
    const sheet = await text(sheetPath);
    if (!sheet) throw new Error('The Excel file has no sheet.');
    const shared = await text('xl/sharedStrings.xml');
    const strings = shared ? byTag(xml(shared), 'si').map((si) => byTag(si, 't').map((t) => t.textContent).join('')) : [];
    const rows = [];
    for (const row of byTag(xml(sheet), 'row')) {
      const values = [];
      let next = 0;
      for (const cell of byTag(row, 'c')) {
        const ref = cell.getAttribute('r');
        const index = ref ? columnIndex(ref) : next;
        next = index + 1;
        const type = cell.getAttribute('t');
        const v = byTag(cell, 'v')[0]?.textContent ?? '';
        let value;
        if (type === 's') value = strings[Number(v)] ?? '';
        else if (type === 'inlineStr') value = byTag(cell, 't').map((t) => t.textContent).join('');
        else if (type === 'b') value = v === '1';
        else value = v;
        values[index] = value;
      }
      rows[Number(row.getAttribute('r') || rows.length + 1) - 1] = values;
    }
    return Array.from(rows, (r) => Array.from(r || [], (v) => (v === undefined ? '' : v)));
  }

  // ------------------------------------------------------------- CSV reading
  function readCsv(text) {
    const clean = text.replace(/^﻿/, '');
    const firstLine = clean.split(/\r?\n/, 1)[0];
    const sep = (firstLine.match(/;/g) || []).length > (firstLine.match(/,/g) || []).length ? ';' : firstLine.includes('\t') && !firstLine.includes(',') ? '\t' : ',';
    const rows = [];
    let row = [];
    let field = '';
    let quoted = false;
    for (let i = 0; i < clean.length; i += 1) {
      const c = clean[i];
      if (quoted) {
        if (c === '"' && clean[i + 1] === '"') { field += '"'; i += 1; } else if (c === '"') quoted = false; else field += c;
      } else if (c === '"') quoted = true;
      else if (c === sep) { row.push(field); field = ''; }
      else if (c === '\n' || c === '\r') {
        if (c === '\r' && clean[i + 1] === '\n') i += 1;
        row.push(field); rows.push(row); row = []; field = '';
      } else field += c;
    }
    if (field || row.length) { row.push(field); rows.push(row); }
    return rows;
  }

  /** Rows (arrays of cells) of the first sheet of an .xlsx, .csv or .txt file. */
  async function read(file) {
    const buffer = await file.arrayBuffer();
    const head = new Uint8Array(buffer.slice(0, 2));
    if (head[0] === 0x50 && head[1] === 0x4b) return readXlsx(buffer);
    if (/\.xls$/i.test(file.name)) throw new Error('Old .xls files cannot be read. In Excel use "Save as" > Excel Workbook (.xlsx).');
    return readCsv(new TextDecoder().decode(buffer));
  }

  // ------------------------------------------------------------- xlsx writing
  const CRC = new Uint32Array(256).map((_, n) => {
    let c = n;
    for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c >>> 0;
  });
  const crc32 = (bytes) => {
    let c = 0xffffffff;
    for (const byte of bytes) c = CRC[(c ^ byte) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };

  /** ZIP without compression (Excel opens it fine). */
  function zip(files) {
    const encoder = new TextEncoder();
    const parts = [];
    const central = [];
    let offset = 0;
    for (const [name, content] of files) {
      const nameBytes = encoder.encode(name);
      const data = encoder.encode(content);
      const crc = crc32(data);
      const local = new DataView(new ArrayBuffer(30));
      local.setUint32(0, 0x04034b50, true); local.setUint16(4, 20, true); local.setUint16(8, 0, true);
      local.setUint32(14, crc, true); local.setUint32(18, data.length, true); local.setUint32(22, data.length, true);
      local.setUint16(26, nameBytes.length, true);
      parts.push(new Uint8Array(local.buffer), nameBytes, data);
      const dir = new DataView(new ArrayBuffer(46));
      dir.setUint32(0, 0x02014b50, true); dir.setUint16(4, 20, true); dir.setUint16(6, 20, true);
      dir.setUint32(16, crc, true); dir.setUint32(20, data.length, true); dir.setUint32(24, data.length, true);
      dir.setUint16(28, nameBytes.length, true); dir.setUint32(42, offset, true);
      central.push(new Uint8Array(dir.buffer), nameBytes);
      offset += 30 + nameBytes.length + data.length;
    }
    const size = central.reduce((n, p) => n + p.length, 0);
    const end = new DataView(new ArrayBuffer(22));
    end.setUint32(0, 0x06054b50, true); end.setUint16(8, files.length, true); end.setUint16(10, files.length, true);
    end.setUint32(12, size, true); end.setUint32(16, offset, true);
    return new Blob([...parts, ...central, new Uint8Array(end.buffer)], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
  }

  const escXml = (v) => String(v).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '');
  const columnName = (i) => (i >= 26 ? columnName(Math.floor(i / 26) - 1) : '') + String.fromCharCode(65 + (i % 26));

  /** An .xlsx file with one sheet. Numbers stay numbers; the first row is bold. */
  function writeXlsx(rows, sheetName = 'Sheet1') {
    const body = rows.map((row, r) => `<row r="${r + 1}">${row.map((value, c) => {
      const ref = `${columnName(c)}${r + 1}`;
      const style = r === 0 ? ' s="1"' : '';
      if (typeof value === 'number' && Number.isFinite(value)) return `<c r="${ref}"${style}><v>${value}</v></c>`;
      if (value === '' || value == null) return '';
      return `<c r="${ref}" t="inlineStr"${style}><is><t xml:space="preserve">${escXml(value)}</t></is></c>`;
    }).join('')}</row>`).join('');
    const widths = (rows[0] || []).map((_, c) => Math.min(48, Math.max(10, ...rows.map((row) => String(row[c] ?? '').length + 2))));
    const files = [
      ['[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>'],
      ['_rels/.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'],
      ['xl/workbook.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="${escXml(sheetName).slice(0, 31)}" sheetId="1" r:id="rId1"/></sheets></workbook>`],
      ['xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'],
      ['xl/styles.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf xfId="0"/><xf fontId="1" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'],
      ['xl/worksheets/sheet1.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>${widths.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${w}" customWidth="1"/>`).join('')}</cols><sheetData>${body}</sheetData></worksheet>`],
    ];
    return zip(files);
  }

  window.Sheet = { read, writeXlsx, readCsv };
})();
