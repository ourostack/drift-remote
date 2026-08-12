# Repository instructions

- Build a native SwiftUI iPhone and iPad app targeting iOS/iPadOS 26.
- Keep Bluetooth HID protocol logic independent from views and covered by deterministic tests.
- Treat the private TestFlight as exploratory hardware validation, not an App Store-ready Bluetooth qualification claim.
- Never add analytics, advertising, tracking, accounts, networking, or third-party dependencies without explicit approval.
- Keep commits atomic and do not include AI attribution in commits or release copy.
- Generate `DriftRemote.xcodeproj` from `project.yml`; do not hand-edit the generated project.
