# Set up your TV from your phone

Approved 2026-12-30.

## Why
Signing in on a TV means typing a username and password with a remote. The phone is already signed in, or is
far easier to type on. The user asked for: scan the code on the TV, sign in on the phone, encrypted from phone to
TV, and the two need not share a Wi-Fi network.

## What it does
1. The TV's sign-in page shows a large code to scan, with "Type it with the remote" under it. If Harbor's service
   can't be reached, today's form is there straight away.
2. In the phone apps (iPhone and Android): Settings, Harbor account, **Set up a TV** opens the camera. Signed out,
   the button is on the sign-in page: the code is scanned first, and the TV is set up once the person has signed in
   or made an account.
3. The phone asks "Set up this TV?" with the TV's name and its code, to compare with the TV in front of them.
4. The TV signs in and opens on Who's watching.

Without the app, the phone's own camera opens the service's page: "Open in Harbor", or username and password.

## Security
- The transport is the existing handover (`service/src/handover.ts`): ECDH to the TV's key with the code mixed in,
  AES-GCM, and the code only in the address's fragment. The service passes on what it can't open.
- From the app, the password never leaves the phone. The TV gets a session of its own (it shows in the account's
  devices and can be signed out there) and the vault key.
- A new session is only made for a request with both a valid access token and that session's refresh secret, so a
  leaked access token, good for an hour, can't be turned into a lasting sign-in. At most 10 an hour per account.
- The page can't do that: it seals username and password to the TV, which signs in as if they had been typed there.
- A code someone else sends could sign *their* TV in to your account. So nothing is sent without the confirmation,
  which shows the TV's name and code and says to go on only if the TV shows that code.
- A child's profile can't set up a TV. A link from outside waits until a profile is open; right after a sign-in
  it is asked at once.
- Codes end after ten minutes.

## Approaches
- **App and page over the existing handover (chosen).** Works on any network, no typing when signed in.
- Page only: quicker, but the password is typed every time and passes to the TV.
- Finding the TV over Wi-Fi: needs both on one network.

## Not included
Making an account on the page; typing the code in the app (the phone's own camera and the page cover it);
setting up a Mac or PC this way; https links that open the app directly.
