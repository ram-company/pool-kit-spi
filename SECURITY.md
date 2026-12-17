# Security

Report a vulnerability privately through this repository's **Security** tab: choose **Report a vulnerability**. Please do not open a public issue for it.

Say what an attacker can do, on which commit or version, and how to reproduce it. We will tell you when a fix ships.

PoolKitSPI reads files and interfaces macOS does not document, in a tool with access to people's photos, so reports about these are the most useful:

- a Photos library file, database or copy on disk that makes it crash, hang or run something
- a way for photos, faces or anything read from the library to leave the device
- a file read from outside the Photos library it was pointed at
