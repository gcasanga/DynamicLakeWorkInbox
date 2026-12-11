# Work Inbox — DynamicLake Plugin (Privacy-First)

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-gcasanga-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/gcasanga)

![Compact Live Activity](screenshots/live-activity.png)
![2s Notification Glance & Sneak Peek](screenshots/sneak-peek.png)

Privacy-first unified inbox plugin for [DynamicLake](https://www.dynamiclake.com) covering **Microsoft Outlook**, **Microsoft Teams**, **WhatsApp**, **Messages**, and **Gmail (Google Chrome)** — built specifically for corporate/work Macs.

Automatically localizes live UI to **English** or **Spanish**. Universal binary (`arm64` + `x86_64`).

---

## What's Included (`v1.1.0`)

- **Real macOS App Icons:** Automatically extracts the real system-styled app icons from your Mac for **Outlook**, **Teams**, **WhatsApp**, and **Messages** (plus a matching dark-squircle **Gmail** emblem) so you immediately see which messenger has a new message in the Dynamic Island, side capsule, Sneak Peek, and Lake.
- **2-Second Expand & Shrink Notification Glance:** Whenever a new message or email arrives in any messenger, the Dynamic Island temporarily elevates to high priority and expands smoothly for **2 seconds** (configurable `1–5s`), then shrinks cleanly back down.
- **Privacy Guarantees (Enterprise / Work Safe):**
  - **Zero credentials & zero OAuth tokens.**
  - **Zero network access:** 100% local.
  - **Zero Full Disk Access:** never reads `chat.db`, Outlook/WhatsApp databases, or Chrome cookies.
  - **Zero disk persistence:** hover/glance previews are captured strictly in **volatile RAM** from live Notification Center banners and wiped automatically when unread count drops to `0` or you focus the app.
  - **1-Click Privacy Lock (`eye.slash`)** inside the Lake for screen sharing, plus a **Counts Only (Strict)** mode that hides all text even during the 2-second glance (showing only `"New in Teams (3)"`).

## Required Permission

- **Accessibility** (declared officially in `plugin.json`): reads Dock unread badges (`AXStatusLabel`), Google Chrome Gmail tab titles (`Inbox (N)`), and transient Notification Center banner text.

## Install / Instalación

1. Download and unzip `WorkInbox-1.1.0.zip` (or run `./build.sh`).
2. Open **DynamicLake Pro / Playground → Settings → Plugins → + Install Local**.
3. Select `WorkInbox.dynamiclakeplugin` and approve **Accessibility** when prompted.

## Support / Apoyar

If you find this plugin useful, consider supporting its development:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-gcasanga-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/gcasanga)

## License

MIT © [gcasanga](https://github.com/gcasanga)
