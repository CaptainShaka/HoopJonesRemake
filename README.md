# Hoop Jones (Godot remake)

A remake of Merit/Megatouch's *Hoop Jones* for the iPhone (2009), made in Godot 4. It plays the same as the original, for preserving the game and playing it on today's computers.

**No original game files are included.** The game reads the art, sounds and text from your own copy of the app (`.ipa`).

## Playing

1. Download your platform from **Releases** (Windows, Linux or web).
2. Put your `.ipa` in the `data` folder that comes with it.
3. Start the game. The first start prepares the art and sounds in a few seconds.

The web version asks for the `.ipa` in the browser.

Tap or click a player to shoot, or press **1** to **4**. **Alt+Enter** switches full screen.

## Running from the source

Open `HoopJones/project.godot` in **Godot 4.7**, put your `.ipa` in a `data` folder at the top of the repo, and press **F5**.

## Options

| Option | What it does |
|---|---|
| `--portable` | Keeps the `.ipa`, scores and prepared files in the game folder. |
| `--basedir <folder>` | Looks for the `.ipa` there. |
| `--savedir <folder>` | Keeps scores and prepared files there. |
| `--moddir <folder>` | Uses files there in place of the app's files with the same name (sounds as WAV). |

Scores and prepared files are otherwise in Godot's user folder for *Hoop Jones* (e.g. `%APPDATA%\Godot\app_userdata\Hoop Jones` on Windows).

## Legal

An unofficial fan project, not affiliated with Merit Entertainment, Megatouch or AMI Entertainment, whose trademarks and copyrighted art, sounds and text are not included. The remake's code is public domain under [the Unlicense](LICENSE). The fonts in `HoopJones/assets/fonts` keep their own licenses; emoji in player names are drawn with [Twemoji](https://github.com/twitter/twemoji) (© Twitter, Inc and other contributors, CC BY 4.0).
