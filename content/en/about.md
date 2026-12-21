# Data sources

This site indexes a locally stored archive of publicly published Bilibili columns about ComfyUI workflows. Every column keeps its original title, author UID, publish date and source link; titles and prompts are never translated or rewritten.

- A column is included only when at least one image contains a valid ComfyUI workflow prompt.
- Images without workflows stay visible with the column, but they never produce prompt entries or model usage.
- Raw workflow JSON, original image files and local paths are not published. Only allow-listed fields, thumbnails and preview images are exported.

# How data is updated

Data is generated entirely on the maintainer's machine from the pre-crawled local archive. The updater does not call Bilibili APIs, does not need cookies, and does not depend on cloud fetching. After each update, data is validated against the JSON Schema, checked for referential integrity and scanned for privacy leaks before the static site is built locally.

Local model scan results come only from the maintainer's machine and are never overwritten as “missing” in the cloud. Newly seen models remain “not checked” until a local scan runs.

# Attribution and corrections

All images and columns remain the property of their original authors. This site only organizes public information and links back to the source; no additional license is claimed.

To request a correction or removal, contact the maintainer through the repository issue tracker or the original column. Please include the source link and a short explanation.

# Privacy

This site does not collect visitor personal data and has no backend service or runtime database. It is fully static; search and filtering run entirely in the browser.