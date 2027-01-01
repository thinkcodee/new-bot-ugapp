# NewBot privacy notice

[简体中文](PRIVACY.zh-CN.md) · [Private reporting](SECURITY.md)

This notice covers the desktop and standalone mobile apps in this repository. Installed releases may differ. On the phone, the notice is also available offline in Settings → Privacy policy.

## Where data lives

- **Desktop** stores chats, tasks, memories and preferences under `~/.new-bot` and the configured data directory. The default database is `data/app.db`. The library, skills, mini apps, debug records and backups may contain private material. Check older copies after moving data.
- **Mobile** stores local chats, Bots, drafts, pending pictures, notes, handoffs, computer labels and some remote drafts in the app's `phone.db`. Database upgrades can leave rollback copies in the same directory. Neither chat database has separate database encryption. Use a device lock and disk protection.
- **Credentials** use system secure storage on mobile. Desktop uses Electron's system storage interface for model and search credentials, MCP logins, backup credentials and phone pairing identity. Protection depends on the operating system and available key store.

## What leaves a device

| Action | Recipient and data |
| --- | --- |
| Local mobile chat or short task | The selected model can receive the Bot name, duties, memory, summary, preferred name, up to 60 recent messages, current input and selected picture. The app re-encodes pixels before transmission to remove original metadata. Faces, text, location clues in the picture and document text in your input remain visible. |
| Desktop chat, tasks and routines | The model can receive instructions, history, memory, attachments and tool results. Some requests fall back to the main model when a selected model is unavailable. Summaries and background decisions can also generate requests. |
| Accounts, testing, search and tools | Model lists and tests contact the selected service. Searches send queries to the chosen provider. Websites, MCP servers, coding tools, skills and commands may access files and external services. Review scheduled tasks and use trusted services. |
| Pairing and handoffs | The phone and authorized computer exchange device identity, shared Bot information, chats or task status over the local network. The computer may submit your messages and selected excerpts to configured models or tools. Revoke access in the computer's device settings. |
| Mac execution (optional) | Once approved, messages and answers from your phone work like desktop chat. Configured models and tools may receive history, memory, files and tool results. Bots can run commands, read or write files outside the Library, use external services and delegate to other Bots. Only enable this for trusted phones. Local and remote execution require separate approval. Work already accepted may continue after you withdraw approval. |
| Tailscale remote access (optional) | A paired phone needs separate approval. By default it receives only selected Bot names. Remote access can include all permissions granted to that phone locally. Depending on your choices, the phone can view chat history, groups and Library text, assign tasks or manage routines. Text-only chat shares the message and recent chat with the Mac’s main model. Tasks may use configured models and tools. [Tailscale](https://tailscale.com/privacy-policy) may collect device names, IP addresses, node public keys and connection logs. NewBot uses HTTPS. [Tailscale relays](https://tailscale.com/docs/reference/derp-servers) may forward encrypted traffic. Pause or revoke remote access separately on your Mac. |
| Android updates | By default, NewBot checks `www.newbot.app` for updates when you open or return to the app, at most once every 24 hours. You can turn off automatic checks or check manually in Settings → NewBot → What’s new. NewBot downloads the APK from GitHub Releases only when you choose to update. Each service can see your IP address. NewBot sends no chats, pairing details or device identifiers with these requests. |
| Updates, backups and links | Desktop checks GitHub for updates and may download the LiteLLM model catalog. Release follow-ups and skill installs may also contact GitHub. Backups go to selected locations. Synced folders can upload copies. External sites and feedback recipients receive the requests or material you submit. |

Providers may log requests, IP addresses and times. Check custom endpoints and provider retention terms. To limit outbound requests, review routines, models, search, tools and device grants.

## Phone permissions

Camera access enables scanning and photos. The photo and file pickers supply selected materials. Dictation uses the microphone and system speech service, which may process audio online. Local network access connects to computers. Notifications may appear on the lock screen. Manage permissions and previews in system settings. Sharing, copying and exporting can create external copies.

When you choose to update from NewBot, Android may ask you to allow installs from this source. You still confirm installation in the system dialog. Checking for updates requires no installation permission.

## Retention and deletion

- After importing data or restoring a backup on the computer, pair the mobile app again. Moving the same data directory preserves access.
- If the original computer was removed, the pairing changed or handoff access was revoked, stop following the pending receipt and confirm deletion of the receipt and its excerpts on this phone. This leaves computer tasks and data intact.
- If secure storage cannot delete an old key after replacing or disconnecting a model account on the phone, the app records the name of the credential to delete. Unlock the device and retry in Settings → Model services.
- Deleting a mobile message or note removes it from the current database and clears the corresponding summary. Quotes, drafts, copied notes, handoff text and older backups need separate handling.
- Restore local Bots for 7 days or choose **Delete permanently** sooner. Cleanup runs at the next launch or foreground transition after expiry. Finish pending work and disconnect individual models first. Removing one Bot preserves shared upgrade backups.
- Settings → Data lets you delete all upgrade backups separately or confirm erasure of phone app data, keys and pairings. Unlock the device and retry if interrupted. Erasure leaves computer tasks and grants, provider records, the photo library, system caches and external backups untouched.
- Desktop message deletion hides records with a deletion marker. Original rows may remain. After 7 days, dismissed desktop Bots leave the recycle bin and their records can stay in the database. Use permanent deletion during the recovery window and review library files, exports, backups and pre-upgrade folders separately. Deletion cannot guarantee physical erasure of every historical byte.

## MCP and older versions

On first reading a valid `mcp.json` containing `env` or `headers`, desktop encrypts the whole configuration and verifies it can be read back before replacement. If secure storage is unavailable, the original file stays in place and any existing plaintext still needs protection. Earlier versions and external tools may be unable to read the new format. Other configurations remain readable. Keep secrets out of commands, arguments, URLs and custom fields. Migration leaves older backups and Git history unchanged.

Contact maintainers privately using the [security reporting instructions](SECURITY.md).
