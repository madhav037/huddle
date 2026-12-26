# Installing ETP on an iPhone

ETP isn't on the App Store, so you install it with a free app called **SideStore**. You need your Windows laptop **once**, for about 20–30 minutes. After that everything happens on the phone.

**You'll need:**
- your iPhone and its cable
- a Windows laptop (64-bit, almost every laptop is)
- your Apple ID and password (the one on your phone)
- your ETP username and password (Madhav sends you these)

---

## Part 1: On the laptop (once)

1. **Install iTunes.** Get it from the Microsoft Store: https://apple.co/ms. You won't use iTunes itself; it only lets the laptop talk to the iPhone.
2. **Install iloader.** Go to https://github.com/nab138/iloader/releases/latest, download **`iloader-windows-x64.msi`**, open it and click through the installer.
   > Only download iloader from that GitHub page or https://iloader.app. Other sites offering it aren't official.

## Part 2: Get the phone ready

3. On the iPhone, install **LocalDevVPN** from the App Store (it's free). Don't open it yet.
4. Plug the iPhone into the laptop with the cable and unlock it. If the phone asks **"Trust This Computer?"**, tap **Trust** and enter your passcode.

## Part 3: Put SideStore on the phone

5. Open **iloader** on the laptop and **sign in with your Apple ID**. If Apple sends a code to your phone, type it in.
   > Your Apple ID only signs the app so the iPhone accepts it. Nothing is bought, and it isn't shared with Madhav.
6. Click **Install SideStore (Stable)**. Pick the plain SideStore option, **not** "LiveContainer". Keep the phone unlocked and plugged in until iloader says it's done.

You can unplug the phone now. You're done with the laptop.

## Part 4: Switch it on, on the phone

7. **Turn on Developer Mode:** Settings → Privacy & Security → scroll to the bottom → **Developer Mode** → on. The phone restarts; after it does, tap **Turn On** when it asks.
8. **Trust your Apple ID:** Settings → General → **VPN & Device Management** → tap your Apple ID email → **Trust**.
9. Open **LocalDevVPN** → tap **Connect**. Allow it to add a VPN when iPhone asks. (It doesn't send your internet anywhere; it just lets SideStore talk to the phone.)
10. Open **SideStore**. If it asks you to sign in, use the same Apple ID as in step 5.

## Part 5: Install ETP

11. In SideStore, go to **Sources** → tap **+** → paste this link and tap **Add**:

    ```
    https://github.com/madhav037/huddle/releases/latest/download/altstore-source.json
    ```

12. Tap the ETP source, then tap **ETP** → **Free** / **Install** and wait for it to finish (keep LocalDevVPN connected).
13. Open **ETP** from your home screen and log in with the username and password Madhav sent you. 🎉

---

## Keeping it working

**Refresh at least once a week.** Apps from a free Apple ID stop opening after 7 days unless they're refreshed:

1. Open **LocalDevVPN** → **Connect**
2. Open **SideStore** → **My Apps** → **Refresh All**

Setting a weekly phone reminder for this helps. Being on Wi-Fi or mobile data is enough; you don't need the laptop.

> ⚠️ If **SideStore itself** expires (more than 7 days without a refresh), you'll need the laptop again to redo Part 3. ETP's data is safe on the server either way; nothing is lost.

**Updates:** when ETP tells you a new version is out, open **SideStore** → **My Apps** → tap **Update** next to ETP. (The button inside ETP says "Update in AltStore"; on SideStore it just copies the link, so go to SideStore yourself.)

**What's different on iPhone:** there are no notifications and no home-screen widgets yet. Everything else works the same as Android.

## If something goes wrong

| Problem | Try this |
|---|---|
| iloader doesn't see the phone | Unlock the phone, unplug and plug it back in, tap **Trust** again. Try another cable or USB port. Make sure iTunes is installed, then restart the laptop. |
| "Maximum number of apps" | A free Apple ID can only have 3 sideloaded apps (SideStore counts as one). Delete other sideloaded apps in SideStore → My Apps. |
| ETP won't install or refresh | Is LocalDevVPN showing **Connected**? Connect it and try again. |
| Error mentioning a **pairing file** | Happens after resetting the phone or a big iOS update. Redo Part 3 with the laptop. |
| "Untrusted Developer" when opening an app | Redo step 8. |
| Anything else | Take a screenshot of the error and send it to Madhav. |
