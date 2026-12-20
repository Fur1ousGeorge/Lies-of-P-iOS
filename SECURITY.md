# Security and privacy

Use the Security tab’s **Report a vulnerability** option for a private report. Include a minimal description, the affected release and a reproduction using synthetic data. Keep personal information, private keys, team IDs, device identifiers, signing files, game binaries, real saves and unredacted logs out of issues and pull requests.

## Building safely

- Download the release from this repository. Review the scripts and use your own unmodified Mac installation and development signing setup. No script needs administrator privileges.
- Keep build outputs and logs local. An IPA contains both proprietary software and a device provisioning profile. Never submit a certificate, key, profile, Apple password or token to a third-party builder.
- Provisioning is a separate step that can register a device and App ID with Apple. Installation and transfer target the device you specify. Local verification checks layout and signing. It cannot establish that your original game or tools are trustworthy.
- The game runs as a development-signed app. Its Documents folder is exposed through file sharing. Runtime diagnostics may include local paths. No network isolation guarantee is made.
- Cloud access is opt-in. Only use your own unshared iCloud Drive folder. A person with write access could replace both a save and its manifest. The file hashes check consistency and cannot authenticate the person who supplied the files.
- Save sync is experimental. Back up before testing and stop if both devices changed. The Mac helper can replace the local save set after making a backup.
