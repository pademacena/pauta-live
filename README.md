# Pauta

Live help during your calls, on macOS. Pauta floats over the call, captions what people say, translates it, and suggests an answer when someone asks a question.

[Website](https://pademacena.github.io/pauta-live/) · [Português](README.pt-BR.md)

![Pauta suggesting an answer in Portuguese, with the English translation](docs/img/answer-en.png)

## What it does

- **Captions and translation.** Listens to English, Spanish, French or Portuguese; shows the translation in English or Portuguese.
- **Answers without a click.** After a pause, it decides whether someone needs an answer. You can turn this off.
- **Explains, answers your own questions and summarizes** the conversation.
- **Uses your notes** (.md or .txt) and, with Claude Code, **your plugins and connectors**, read-only.

## Requirements

- macOS 26 or later on Apple Silicon
- Command Line Tools: `xcode-select --install` (Xcode is not needed)
- One account to answer:

| Option | What you need |
| --- | --- |
| Ollama | Ollama running with a model |
| Claude API | An Anthropic API key |
| OpenAI API | An OpenAI API key |
| Other API | An address compatible with the OpenAI API |
| Terminal command | `claude` (Claude Code) or `codex`, already signed in, or your own alias, function or script for them |

For terminal commands, Pauta runs the official program on your Mac and never reads its credentials. Check that your plan's terms allow this use. An API key or a local model avoids the question.

## Build and install

There is no ready-made download: you build the app on your Mac, with one command.

**1. Check your tools.** You need the Command Line Tools with the macOS 26 SDK or later:

```sh
xcode-select --install       # skip if already installed
xcrun --show-sdk-version     # must print 26 or higher
```

If it prints a lower number, update the Command Line Tools in System Settings > General > Software Update.

**2. Download and build:**

```sh
git clone https://github.com/pademacena/pauta-live.git
cd pauta-live
./app/build.sh
```

It ends with `Ready:` and the path of the app, `app/build/Pauta.app`.

**3. Install and open:**

```sh
cp -R app/build/Pauta.app /Applications/
open /Applications/Pauta.app
```

**4. First launch.** Choose your language, the language they speak and the account that answers. Pauta has no Dock icon: look for the caption bubble in the menu bar.

**5. Allow audio.** Press **Listen** and accept the macOS requests. If captions do not show up, check System Settings > Privacy & Security:

- **Screen & System Audio Recording**, to hear the call
- **Microphone**, only if you also want your own voice

The first time you use a language, macOS downloads its speech and translation files.

### Update

Quit Pauta from the menu bar icon, then run this in the `pauta-live` folder:

```sh
git pull
./app/build.sh
rm -rf /Applications/Pauta.app
cp -R app/build/Pauta.app /Applications/
open /Applications/Pauta.app
```

Your settings and keys are kept.

### Uninstall

First remove any API accounts in Settings > Accounts, which deletes their keys from the Keychain. Then quit Pauta and run:

```sh
rm -rf /Applications/Pauta.app
defaults delete com.opaulodev.pauta
rm -f ~/Library/Logs/Pauta.log
```

### Common problems

| Problem | What to do |
| --- | --- |
| `swiftc: command not found` or an SDK error | Install or update the Command Line Tools (step 1) |
| "No sound coming in" | Allow Pauta in Screen & System Audio Recording, then quit and open it again |
| `claude` or `codex` is not signed in | Run `claude auth login` or `codex login` in Terminal |
| Ollama is not running | Open Ollama and download a model with `ollama pull <model>` |

The build is signed locally, for use on your own Mac. It is not notarized, so do not redistribute the built app.

## Privacy

- Audio, transcription and translation stay on your Mac. Audio is never written to disk.
- The conversation text and the notes you selected go to the account you chose, when Pauta answers, explains, searches or summarizes. With automatic answers on, that happens after pauses in the conversation.
- API keys are stored in the macOS Keychain and sent only to the address you set. Unencrypted `http` is accepted only on this Mac or, without a key, on your local network.
- Conversations and notes marked as work only go to accounts you marked "May receive work".
- Plugin searches cannot use the terminal or write anything. Common secret files are blocked; to block more, run `defaults write com.opaulodev.pauta bloquear "private/**,*.kdbx"`. This lowers the risk, but does not remove it: enable only plugins you trust.
- `~/Library/Logs/Pauta.log` records steps and word counts, never what was said.

**Tell people before you transcribe a conversation.** Many places require consent. Follow local law and your company's rules.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⌃⌥R | Suggest an answer |
| ⌃⌥E | Explain what they are saying |
| ⌃⌥P | Show or hide Pauta |

## Known limits

- Technical English words spoken inside another language are often transcribed wrong.
- With your microphone on and no headphones, other voices are heard twice.
- The windows are visible when you share your whole screen, unless you turn on "Hide Pauta when sharing the screen". It depends on macOS and on the call app, so test it first. The menu bar icon stays visible.
- Plugins only work with Claude Code commands.
- Local models with a small context window may cut long summaries.

## Development

Swift, no dependencies. Code identifiers and comments are in Portuguese; every interface text has both languages side by side, as `L("português", "English")`.

Test without a call. The windows stay invisible, preferences are not saved, and images of the windows go to the folder in `-foto`:

    ./app/build.sh --test
    say -o /tmp/test.aiff "How would you find the slow queries in production?"
    mkdir -p /tmp/pauta
    app/build/nova/Pauta.app/Contents/MacOS/Pauta -arquivo /tmp/test.aiff -tipo pessoal -foto /tmp/pauta -espera 26

This sends the test sentence to the selected account.

## License

[Apache 2.0](LICENSE). Not affiliated with Anthropic, OpenAI or Ollama.
