# Steam submission

What the Steam build does, and what's left to do by hand. Checked against Valve's review, onboarding,
content survey and Steam Deck pages on 2026-12-16 (partner.steamgames.com/doc).

## Build it

    python tools/steam_build.py                                      # Windows + Linux into build/steam/
    python tools/steam_build.py --app APP --windows DEPOT --linux DEPOT   # ...and the upload script

It uploads nothing, and fails if server, site, tool or credential files get into the pack. Try the
Steam version without exporting: `godot --path . -- --steam`.

## What's different in the Steam build (scripts/store_build.gd)

| Left out | Why |
|---|---|
| Self-updater, Auto-update setting | Steam delivers updates; a game that swaps its own exe looks like malware |
| Server notice and its "playtest over" wall | A paid game mustn't be switched off from outside |
| "Use my music app" | Runs a hidden PowerShell helper |
| Spotify | Spotify's developer policy doesn't allow games |
| Custom maps (TS Trails, Broad Street) | Other people's maps; no permission on file |

In every build: credits, licences and privacy under Settings > About, `/mute` in chat, real part
logos painted off the bike and helmet, and the bike is called "Downhill".

## Only the owner can do

- [ ] Steamworks account: identity, bank and tax details, $100 fee. Earliest release is 21 days after paying.
- [ ] Coming Soon page up for at least 2 weeks before release. Send the store page for review at least
      7 business days before you want it up.
- [ ] Store page: description, 5+ gameplay screenshots, gameplay trailer, capsule art, system
      requirements, support contact. List only features the build has (no achievements, Steam Cloud or
      Workshop: the game doesn't use them).
- [ ] Content Survey > AI: say truthfully what players see or hear that was made with AI.
- [ ] Basic Info > third-party account: the optional Loam account, needed for riding online.
- [ ] Get permissions in writing: cobbomusic (music, for a paid game) and the developer of the game that
      inspired this one.
- [ ] Decide about the downhill bike. The logos are off, but the frame is still the shape of a real
      Santa Cruz V10 and "SANTAS SHOES" plays on that name. A licence for the 3D model doesn't cover
      the bike maker's design or trademark. The own-design dirt jumper has no such problem.
- [ ] Upload the build, set it live on the default branch, play it 5+ minutes through Steam.
- [ ] Review notes: no account needed to play; how to sign up and find another rider online; the
      server must be up during the review.

## Worth doing, not required

- Delete-my-account button (needs a server change). Players can't delete an account in the game today.
- Steam Deck "Verified": 30 fps and readable text at 1280x800 haven't been tested.
- macOS on Steam: needs an Apple developer account to sign and notarise, so there's no Mac preset.
