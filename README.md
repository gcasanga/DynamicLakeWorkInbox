# Work Inbox — DynamicLake Plugin (Privacy-First)

Privacy-first unified inbox plugin for [DynamicLake](https://www.dynamiclake.com) covering **Microsoft Outlook**, **Microsoft Teams**, **Messages**, and **Gmail (Google Chrome)** — built specifically for corporate/work Macs.

Automatically localizes live UI to **English** or **Spanish**. Universal binary (`arm64` + `x86_64`).

---

## Privacy Guarantees (Enterprise / Work Safe)

- **Zero credentials & zero OAuth tokens:** never asks for work or personal logins.
- **Zero network access:** 100% local.
- **Zero Full Disk Access:** never reads `chat.db`, Outlook databases, or Chrome cookies.
- **Zero disk persistence:** hover previews (sender — subject) are captured only from live macOS Notification Center banners into **volatile RAM**, never logged or saved, and automatically wiped when unread count drops to `0` or you focus the app.
- **Bystander-safe by default:** the compact notch displays **only an icon + unread count**. Senders/subjects appear only on hover (`Sneak Peek`) or click (`Lake`), with a **1-click Privacy Lock (`eye.slash`)** inside the Lake for screen sharing.

## Required Permission

- **Accessibility** (declared officially in `plugin.json`): reads Dock unread badges (`AXStatusLabel`), Google Chrome Gmail tab titles (`Inbox (N)`), and transient Notification Center banner text.

## Install / Instalación

1. Download and unzip `WorkInbox-1.0.0.zip` (or run `./build.sh`).
2. Open **DynamicLake Pro / Playground → Settings → Plugins → + Install Local**.
3. Select `WorkInbox.dynamiclakeplugin` and approve **Accessibility** when prompted.

## License

MIT © [gcasanga](https://github.com/gcasanga)
