# 🌐 open-tabs

A macOS command-line tool that opens multiple Chrome tabs of the same URL with a single command.

Built with safety in mind - includes URL verification, resource warnings, cancellation support, and a hard tab limit to protect your system.

> **🍎 macOS only.** This tool uses AppleScript to control Google Chrome, which is a macOS-specific technology. It will not work on Windows or Linux.

## Installation

1. Clone or download this repo
2. Move the `open-tabs` script somewhere in your `PATH` (e.g. `~/bin/`):
   ```bash
   mkdir -p ~/bin
   cp open-tabs ~/bin/open-tabs
   chmod +x ~/bin/open-tabs
   ```
3. Make sure `~/bin` is in your `PATH`. Add this to your `~/.zshrc` or `~/.bashrc` if it isn't:
   ```bash
   export PATH="$HOME/bin:$PATH"
   ```
4. Restart your terminal or run `source ~/.zshrc`
5. Verify it works:
   ```bash
   open-tabs --help
   ```

## Usage

```bash
open-tabs <url> <count> [options]
```

| Argument  | Description                                                                                                 |
| --------- | ----------------------------------------------------------------------------------------------------------- |
| `<url>`   | The website URL (e.g. `https://google.com` or just `google.com`). Only `http://` and `https://` are accepted |
| `<count>` | Number of tabs to open (1-25)                                                                               |

## Examples

```bash
# Open 5 Google tabs
open-tabs https://google.com 5

# Open 3 tabs - automatically adds https://
open-tabs example.com 3

# Preview what would happen without opening anything
open-tabs github.com 12 --dry-run

# Skip the URL check (useful for localhost / intranet)
open-tabs localhost:3000 4 --no-verify
```

## Options

| Flag                          | Description                                                          |
| ----------------------------- | -------------------------------------------------------------------- |
| `-h`, `--help`, `help`       | Show help message and exit                                           |
| `-v`, `--version`, `version` | Show version number and exit                                         |
| `--dry-run`                   | Preview what would happen without opening tabs or contacting the URL |
| `--no-verify`                 | Skip the URL reachability check                                      |

## Safety & Resource Protection

This tool is designed to be safe by default. You shouldn't be able to accidentally overwhelm your system.

### Tab limits

Each Chrome tab uses **50-300 MB of RAM** depending on the site. Heavy sites with video, JavaScript apps, or ads use even more. To prevent accidental system slowdowns:

| Tab count | What happens                                                  |
| --------- | ------------------------------------------------------------- |
| 1-9       | ✅ Opens immediately, no warnings                              |
| 10-14     | ℹ️ Info notice with estimated RAM usage                        |
| 15-25     | ⚠️ Warning with RAM estimate - requires confirmation (y/N)    |
| 26+       | 🚫 **Hard block** - command refuses to run                    |

If you need more than 25 tabs, just run the command multiple times. Or fork the repo and change `MAX_TABS` in the script.

### Cancellation

Tabs open one at a time with a progress counter. **Press `Ctrl+C` at any time** to stop - tabs already opened will remain, but no new ones will be created.

```
Opening 10 tab(s) of https://google.com in Chrome...
Press Ctrl+C at any time to stop.

  [1/10] opened
  [2/10] opened
  [3/10] opened
^C
⛔ Cancelled! 3 of 10 tab(s) were opened before you stopped it.
```

### URL verification

Before opening any tabs, `open-tabs` checks that the URL is reachable by making one request to it with `curl`. The page is downloaded and thrown away, never saved. The check gives up after 5 seconds and follows up to 10 redirects, but only to `http://` or `https://` addresses. This catches:

- **Misspelled domains** - e.g. `gooogle.com` instead of `google.com`
- **Dead pages** - 404 errors, access denied, etc.
- **Server issues** - 500 errors, timeouts
- **Redirect problems** - redirect loops, or redirects to a non-web address

In all cases you're shown what went wrong and given the choice to proceed anyway or abort. Use `--no-verify` to skip this check (useful for `localhost` or intranet URLs).

### Chrome detection

If Google Chrome isn't installed, you'll get a clear error with a download link instead of a cryptic AppleScript failure.

### Dry run

Use `--dry-run` to see what would happen without doing any of it. A dry run still checks your arguments (URL format, tab count, the 25-tab limit), but it doesn't contact the URL, open any tabs, or ask for confirmation. It doesn't require Chrome to be installed either:

```
🔍 Dry run - nothing will be opened and the URL won't be contacted.

  URL:     https://google.com
  Tabs:    12
  RAM:     ~1800 MB estimated
  Confirm: no
  Verify:  yes, the URL will be requested once before opening
  Chrome:  running (tabs will open in front window)

Run without --dry-run to open the tabs.
```

## What the Error Messages Look Like

<details>
<summary><strong>Chrome not installed</strong></summary>

```
❌ Error: Google Chrome is not installed.

open-tabs requires Google Chrome to work.

Download it here:
  👉 https://www.google.com/chrome/

After installing, just run this command again.
```
</details>

<details>
<summary><strong>Too many tabs</strong></summary>

```
🚫 Error: 100 tabs exceeds the maximum of 25.

Each Chrome tab uses 50-300 MB of RAM. Opening 100 tabs could
use 15+ GB of memory and slow down your system.

What you can do:
  • Run the command multiple times with smaller counts
  • Example: open-tabs https://google.com 25  (run 4 times)

The 25-tab limit exists to protect your system. If you really
need more, fork the repo and change MAX_TABS in the script.
```
</details>

<details>
<summary><strong>Misspelled or unreachable URL</strong></summary>

```
⚠️  Warning: Could not reach 'gooogle.com'.

Possible reasons:
  • The URL may be misspelled (double-check for typos)
  • You may not be connected to the internet
  • The site may be temporarily down

You entered: https://gooogle.com

Open the tabs anyway? (y/N)
```
</details>

<details>
<summary><strong>404 / page not found</strong></summary>

```
⚠️  Warning: 'github.com' returned HTTP 404 (page not found or access denied).

The server exists but the specific page may not. Check for typos in the URL path.

You entered: https://github.com/this-does-not-exist

Open the tabs anyway? (y/N)
```
</details>

## How It Works

Under the hood, `open-tabs` uses macOS **AppleScript** to communicate with Google Chrome. It tells Chrome to activate, ensures a window exists, and then creates new tabs one at a time (so `Ctrl+C` can interrupt between them).

The URL is handed to AppleScript as an argument, never pasted into the script's text. Quotes or AppleScript code inside a URL can't change what the script does.

## Requirements

- **macOS** (uses AppleScript)
- **Google Chrome** - if not installed, the tool will tell you and link to the download page
- **bash** - ships with macOS by default
- **curl** - used for URL verification (ships with macOS)
- On first run, macOS may ask you to grant your terminal permission to control Chrome - click "OK" to allow it

## Running the Tests

```bash
tests/run-tests.sh
```

The tests swap `osascript`, `curl`, and `pgrep` for stand-ins that only record how they were called. Running them opens no tabs and makes no network requests.

## Built With AI

I designed this tool and made all the product decisions - the feature set, the safety model, the user experience, and how errors should be handled. The code implementation was done with the help of AI. I reviewed, tested, and iterated on everything to make sure it works the way I wanted.

I believe in being transparent about how things are built.

## Disclaimer

This tool is provided as-is under the [MIT License](LICENSE). It automates opening browser tabs, which consumes system resources (RAM, CPU). While safety limits are built in, the author is not responsible for any system performance issues. Use responsibly.

## Uninstall

```bash
rm ~/bin/open-tabs
```

## License

[MIT](LICENSE)
