**Go to Settings → Apps → Safari → Extensions → Reynard Passkeys. Turn the extension on, as well as allow the extension to run in all websites.**

Due to lacking of private entitlements, Reynard cannot request saved Passkeys in iCloud directly. So we'll send the passkey request to Safari to let it handle using a Safari extension, so Safari opens and present the usual iCloud Passkeys prompt. Once the Passkey is approved, the extension sends the result back to Reynard, and Reynard passes that result to the requesting website, and you're signed in! Adding / registering a passkey also works btw.

<img width="300" src="https://github.com/user-attachments/assets/e577e3b9-6687-4881-ab3f-8d2d53090fac" />

https://github.com/user-attachments/assets/b7bd71c1-ae4a-460a-a85e-4c53f58421d7
