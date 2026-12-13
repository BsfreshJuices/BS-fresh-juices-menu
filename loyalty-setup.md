# BS Fresh Juices Loyalty — setup notes

The customer card is served from `loyalty.html` and uses Supabase email OTP only. No phone number, SMS, WhatsApp, or payment service is used.

## Before launch

1. In Supabase Dashboard, open **Authentication → Providers → Email** and make sure email sign-in and email confirmations are enabled.
2. Open **Authentication → Email Templates** and edit the email OTP template so the message displays the one-time code using `{{ .Token }}`. The customer page expects a numeric/email OTP and calls `verifyOtp({ email, token, type: "email" })`; a magic-link-only template is not sufficient.
3. Configure a custom SMTP provider under **Authentication → SMTP Settings** before inviting real customers. Supabase's built-in SMTP is only for testing: it sends only to addresses belonging to the Supabase organization team and is currently limited to 2 messages per hour. Custom SMTP can be configured on the Free plan, but the provider may have its own free quota or charges. Do not assume email delivery is unlimited or free.
4. Set the Supabase Auth Site URL to `https://bsfreshjuices.github.io/BS-fresh-juices-menu/` and add the deployed `loyalty.html` URL to the allowed redirect URLs if the project configuration requires it.
5. Run the complete contents of `loyalty-schema.sql` once in **SQL Editor**. This creates only the loyalty tables/functions and does not change menu products/categories.
6. Test with a non-admin email address: request a code, verify it, confirm a card is created, request a stamp, then approve it from the admin panel. Confirm the stamp appears on the customer's card.
7. Only after testing, publish the development branch to the live site and create/print the fixed QR code pointing to:
   `https://bsfreshjuices.github.io/BS-fresh-juices-menu/loyalty.html`

## Important

- A verified email proves control of that email inbox, not the identity of a person in the shop. Every stamp request stays pending until an admin checks the purchase and approves it.
- Supabase sessions are persisted by the browser client, so a returning customer normally does not need a new code on every visit.
- The SQL has not been run against the live Supabase project, and this branch has not been published. Keep the current live menu/admin untouched until the end-to-end test passes.
