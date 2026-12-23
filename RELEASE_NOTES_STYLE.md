# App update release-note format

Write the actual release changes in the stable GitHub release body. The app
shows a bounded, plain-text version of these notes; links and embedded images
are not loaded inside the update dialog.

To highlight a real feature or important fix, optionally place **one** marker
as the first nonblank line of the release body:

```markdown
<!-- soulstream-update: feature | Improved listening controls -->

### What's new
- Describe the verified changes here.
```

Use `important` instead of `feature` only for a genuinely important update.
The title is plain text, up to 80 Unicode characters; avoid URLs, markup and
control characters. This metadata is hidden in the displayed notes.

If the marker is absent, invalid, duplicated, or not first, the app shows
**Recommended update**. Neither highlighting nor notes make an update mandatory:
the user can always choose Later. When notes cannot be retrieved, a verified
release-page link is offered if available. Do not advertise unshipped features
or fabricate urgency.
