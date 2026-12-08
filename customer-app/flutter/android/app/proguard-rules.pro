# Stripe's Android SDK mentions push-provisioning classes that are not part
# of the app. Without these lines the release build stops with "missing classes".
-dontwarn com.stripe.android.pushProvisioning.**
-dontwarn com.reactnativestripesdk.pushprovisioning.**
