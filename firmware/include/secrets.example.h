// Copy to secrets.h (which Git ignores) and fill in. Never commit the copy.
#pragma once

#define WIFI_SSID "PUT_WIFI_NAME_HERE"
#define WIFI_PASSWORD "PUT_WIFI_PASSWORD_HERE"

#define FIREBASE_API_KEY "PUT_WEB_API_KEY_HERE"
#define FIREBASE_PROJECT_ID "PUT_PROJECT_ID_HERE"

// The board's own Firebase account, with role "device"
#define DEVICE_EMAIL "PUT_DEVICE_EMAIL_HERE"
#define DEVICE_PASSWORD "PUT_DEVICE_PASSWORD_HERE"

// A Groq key for the board only (console.groq.com), for the AI closing
// check. Leave the line out, or as it is, and the check is skipped.
#define GROQ_API_KEY "PUT_GROQ_KEY_HERE"

// Alarm messages, sent by the board (item 14). Who receives them is set in
// the app. Leave any of these as they are and that channel is skipped.
// EmailJS (emailjs.com, connected to a Gmail account). In Account ->
// Security, turn on "Allow EmailJS API for non-browser applications".
#define EMAILJS_SERVICE_ID "PUT_SERVICE_ID_HERE"
#define EMAILJS_TEMPLATE_ID "PUT_TEMPLATE_ID_HERE"
#define EMAILJS_PUBLIC_KEY "PUT_PUBLIC_KEY_HERE"
#define EMAILJS_PRIVATE_KEY "PUT_PRIVATE_KEY_HERE"
// UltraMsg (ultramsg.com), for WhatsApp.
#define ULTRAMSG_INSTANCE "PUT_INSTANCE_ID_HERE"
#define ULTRAMSG_TOKEN "PUT_TOKEN_HERE"
