# Work Inbox — DynamicLake Plugin (Privacy-First)

Unified DynamicLake live activity for **Microsoft Outlook**, **Microsoft Teams**, **Messages**, and **Gmail (Google Chrome)** — built specifically for work Macs with strict local-only privacy.

## Privacy Architecture (Trabajo / Enterprise-Safe)
- **Zero credentials & zero OAuth tokens:** never asks for your work or personal accounts.
- **Zero network access:** 100% local, never sends data anywhere.
- **Zero Full Disk Access:** never reads `~/Library/Messages/chat.db`, Outlook databases, or Chrome cookies.
- **Zero disk persistence:** hover previews (sender/subject) are captured only from live macOS Notification Center banners into **volatile RAM**, never logged or saved to disk, and automatically wiped as soon as unread count drops to `0` or you focus the app.
- **Bystander-safe by default:** the compact notch displays **only an icon + unread count** (no text). Previews appear only on hover (`Sneak Peek`) or click (`Lake`), and the Lake includes a **1-click Privacy Lock (`eye.slash`)** for screen sharing plus a **Clear Previews** button.

## Required Permissions
- **Accessibility** (declared in `plugin.json` for DynamicLake): used locally to read Dock unread badges (`AXStatusLabel`), Google Chrome Gmail tab titles (`Inbox (N)`), and transient notification banner text. No AppleScript Automation prompt and no Full Disk Access needed.

## Install in DynamicLake Pro
1. Open **DynamicLake Pro → Settings → Plugins → + Install Local**.
2. Select `WorkInbox.dynamiclakeplugin`.
3. Approve **Accessibility** when prompted (if not already granted to DynamicLake Pro).
