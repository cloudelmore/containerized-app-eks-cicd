# Blackboard Course Material Downloader

Downloads every presentation, PDF and document from your Blackboard Learn courses into folders that mirror the course menu. It works with both Ultra and Original course views.

## Setup

```bash
pip install playwright
playwright install chromium
```

## Usage

```bash
# Pick courses from a list
python bb_download.py --url https://yourschool.blackboard.com

# One course, by part of its name or ID
python bb_download.py --url https://yourschool.blackboard.com --course "Network Fundamentals"

# Only slides and PDFs from every course
python bb_download.py --url https://yourschool.blackboard.com --all --types pptx,pdf
```

### Convert everything to PDF

```bash
python bb_download.py --url https://yourschool.blackboard.com --all --pdf
```

`--pdf` converts PowerPoint, Word, Excel, OpenDocument, RTF and text files to PDF as they download, then removes the original. Add `--keep-originals` to keep both. This needs [LibreOffice](https://www.libreoffice.org) installed (free, any OS); close any open LibreOffice windows before running. Files that are already PDFs are left alone, and other types (images, zips, videos) are saved as they are.

### Login

On the first run, a browser window opens. Log in as usual, then press Enter in the terminal. The session is saved to `bb_session.json`, so later runs skip the login until the session expires.

Files you already have are skipped, so rerunning only grabs new material.

| Option | What it does |
|---|---|
| `--url` | Your Blackboard address (required) |
| `--out` | Save folder (default `./Blackboard`) |
| `--course` | Only courses matching this text |
| `--all` | All courses, no prompt |
| `--types` | Only these extensions, e.g. `pptx,pdf,docx` |
| `--delay` | Pause between downloads in seconds (default 0.5) |
| `--relogin` | Force a fresh login |
| `--pdf` | Convert Office and text files to PDF (needs LibreOffice) |
| `--keep-originals` | With `--pdf`, keep the original files too |

## Notes

- `bb_session.json` contains your login cookies. Keep it private and never commit it.
- The script uses Blackboard's REST API with your own session, so it can only see what you can see in the browser.
- Some items, such as embedded videos, external links or files behind tests, won't download.
