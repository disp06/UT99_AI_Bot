# VIX — Adaptive Duelist for Unreal Tournament 1999

VIX is a single Godlike opponent with an aggressive playstyle. It learns from human opponents during practice or on a dedicated server. Everyone who duels VIX on the same server contributes to one persistent profile.

## What changes as you play?

- **Movement.** Five times per game second, VIX observes its visible human opponent. Frequent strafing and dodging encourage more sideways dodges and shorter cooldowns. At longer distances VIX can dodge forward to close the gap.
- **Aggression.** VIX starts with an attack style of 80%. Watching opponents rush in can raise it to 100%. A cautious opponent cannot pull it below the starting value.
- **Weapons.** VIX tracks which weapons people use at close, medium and long range. Frags and deaths against humans also influence its own weapon preferences at each distance.
- **Memory.** VIX saves its experience in `VixMemory.ini` across maps and restarts. Standard bots keep their own behavior and contribute no training data.

VIX uses statistical learning and feedback from duel outcomes. Its design builds on SuperAiBotz and SuperAiBotzDebug.

## Downloads

Open the newest successful run under [UT99 compiler](https://github.com/disp06/UT99_AI_Bot/actions/workflows/build.yml) and scroll to **Artifacts**. Sign in to GitHub to download a ZIP.

| Artifact | Use |
| --- | --- |
| **VixBot-UT99** | [Local practice](#play) or an [existing server](#existing-server) |
| **VixBot-Server** | [New Linux dedicated server](#permanent-dedicated-server) with automatic startup |

The dedicated mode runs VIX on the server. Players can join with stock UT99 maps and skins without installing VIX. Remote players see statistics in the console. The graphical menu is available in local games and on the listen host.

## Play

1. Close UT99. Extract the VixBot-UT99 build artifact into your UT99 folder so System contains VixBot.u and VixBot.int. From source on Windows, extract outside the game, double-click Build.bat and enter the game folder. This uses System/ucc.exe, saves previous builds as .bak files and leaves UnrealTournament.ini alone.
2. Start a Practice Session in Deathmatch. Set the normal bot count to zero for a duel, leave a free slot, disable Auto Adjust Skill for consistent comparisons and select **VIX - Adaptive Duelist**. Leave SuperAiBotz and its debug companion disabled.
3. Enter the arena. After the countdown VIX requests a new bot slot. Open the console and type `mutate vix`. Close the console to see the panel. To bind the menu to an unused key, for example F8, enter `set input F8 mutate vix`.

| Command | Result |
| --- | --- |
| `mutate vix status` | Check bot ID, state, player counts and total samples |
| `mutate vix` | Cycle the local statistics and habits pages or print remote statistics |
| mutate vix habits | Show human behavior by distance |
| mutate vix debug | Toggle six recent events and log tracing, local player or admin only |
| mutate vix off | Hide the local panel. Toggle debug separately to stop logs. |

For the permanent dedicated mode see the server guide below. For ordinary DeathMatchPlus, add `?mutator=VixBot.VixArena` to the map URL. Remote players receive console messages. The HUD runs on the local game or listen host. Debug logs can contain display names. Remote admins can toggle the server trace. Stock server population management can retire surplus bots on death. VIX retries after a free slot appears. Use practice mode for a stable duel. Rated ladder play is disabled.

## How it works

The original code allocated brains across the pawn list and applied danger penalties to shared path nodes. This version tracks only the newly assigned player ID and keeps a direct pawn reference. It never writes shared path costs, weapon ratings or other bots' parameters. UT99 still controls navigation, firing and team assignment.

* A visible, living human enemy is sampled five times per game second. No teammates, spectators, waiting players, disconnected pawns, ordinary bots or unrelated fights train VIX.
* Close is below 550 Unreal units, mid is 550 to below 1400, and long begins at 1400. Each band tracks airborne time, active dodge time, sideways speed and signed closing speed. Rush is positive when approaching. Falling can also count as airtime.
* The first 120 samples form an average. Subsequent samples receive 1/120 weight. Confidence reaches full strength after 40 samples per band. Once per second VIX adjusts jump tendency, strafing and combat style.
* Each band remembers up to 16 weapon classes. Human usage guides imitation and human duel wins and losses update a bounded preference with 15% new evidence. The equipped weapon at scoring time is a proxy, so delayed projectiles can be misattributed. UT chooses the final weapon from available options. No scripted position copying or neural network training.
* Damage totals reflect the damage hook, before any subsequent health or armor changes. K/D excludes bots and suicides. A match counts once after human contact. VixMemory.ini in the active UT configuration directory saves on duel frags, every 20 seconds when dirty and at game end. Close UT and rename this file to reset or back it up. Old multi-bot profiles are deliberately excluded.

## Aggressive movement

Keep your existing VixMemory.ini. VIX starts with 80% attack style. Positive human closing speed raises this toward 100% in each range band. Backpedaling can bring it back to baseline. The signed Rush column still shows both directions. The new approach history begins with the first human encounter after upgrading.

During visible human fights VIX can launch a forward dodge beyond 550 units or a lateral dodge on either side. Each uses 1.5 times ground speed, keeps perpendicular momentum and adds 160 vertical speed. Observed human dodging and strafing shorten the cooldown and encourage side dodges. VIX checks clearance and landing support and skips these bursts on lifts, in low gravity, in water and during airborne movement. Stock bot navigation and reflexes remain active.

The first panel shows attack style and scripted dodges this match / career. The attack value is a style setting, not a probability. Debug logs show direction and range. CareerBursts minus PursuitBursts gives the lifetime sideways total. For a test, fight in an open, level area, then close to within 550 units. Look for forward and side events at range and only side events up close. Native bot dodges are excluded from these counters.

## Verification checklist

Play a duel, strafe and jump for 30 seconds, then inspect the habits page. Move to long range and switch weapons. Check that the samples move to that band. Change maps and verify that career counts persist and match counts restart. Add two ordinary bots and spectate. Check that VIX fighting them leaves human counters unchanged. Try friendly fire in team mode and check the same exclusion. Test a remote non-admin and confirm debug stays off. The automated server startup check does not exercise human input or rendering.

## Permanent dedicated server

Use a fresh Debian 12 or Ubuntu 24.04 amd64 VM with systemd. For Proxmox enable Start at boot on the VM. Install inside the VM. Keep management interfaces private. The installer uses apt, downloads the 436 dedicated server from a pinned mbovijn/ut99-build-tools mirror and the OldUnreal 469e x86 patch from GitHub, and sets up the utvix user and vix.service. Use it if you accept the server and patch licenses. The archive contains the compiled mod and setup files only.

Download and extract **VixBot-Server** from the build artifacts. In the extracted directory, optionally put your existing VixMemory.ini next to install.sh before installation. Run these commands once.

    sudo bash install.sh
    sudo systemctl status vix --no-pager
    sudo grep '^GamePassword=' /opt/utvix/System/VixServer.ini
    sudo journalctl -u vix -n 80 --no-pager

Look for VIX joined and bots=1 humans=0. Allow inbound UDP 7777 from your player IP at the provider, Proxmox and guest firewalls as applicable. If the VM uses NAT, forward UDP 7777 to the VM's fixed LAN IP. No forwarding is needed with a directly assigned public IP. Optional UDP 7778 serves browser queries. The installer never changes firewall rules. A private VPN is another option. Web admin is disabled. Use a unique game password, separate from admin and system credentials.

Open the UT99 console and enter `open YOUR_IP:7777`. Supply GamePassword at the prompt. If needed, use `open YOUR_IP:7777?password=YOUR_GAME_PASSWORD` on a private PC. The console can retain history. Check `mutate vix status`, `mutate vix` and `mutate vix habits`. Dedicated players see text in the console. The graphical panel is local only. An authenticated admin can toggle `mutate vix debug` and inspect server logs.

### Existing server

Stop UT. Back up the System folder. Copy System/VixBot.u and System/VixBot.int into the server's System folder. Keep the existing memory file. Leave VixBot out of ServerPackages. Use stock skins and maps. Set MinPlayers=0, InitialBots=0, bTournament=False and bChangeLevels=False under [Botpack.DeathMatchPlus]. Set GamePassword and a separate random AdminPassword under [Engine.GameInfo]. Run from System with this map URL after the server command on Linux or Windows.

    DM-Deck16][?game=VixBot.VixDeathMatch?mutator=VixBot.VixArena?MaxPlayers=1?FragLimit=20?TimeLimit=15

Quote the whole URL. This mode is for VIX alone. Disable other bot managers. One human can join. VIX waits through the pre-match phase, and only human encounters train the shared profile. The same map repeats. To rotate maps set bChangeLevels=True and configure your UT Deathmatch map list. Preserve the game and mutator options in any external map switcher.

### Maintenance

The systemd service restarts after exits and reboots. Stop with `sudo systemctl stop vix`, start with `sudo systemctl start vix`, follow with `sudo journalctl -fu vix`. Save a copy of /opt/utvix/System/VixMemory.ini after human play. Allow 20 game seconds for the periodic save before stopping. Use `sudo systemctl restart vix` after editing /opt/utvix/System/VixServer.ini. For updates stop the service and replace only the two VixBot files. The installer refuses an existing service, installation directory or account. If installation fails, inspect the first error and resume the failed steps or restore your fresh VM snapshot.

To verify a session, check the bot ID before and after a frag on the same map. One bot should remain. Play until the sample count increases, reconnect after a restart and confirm the career total persisted. A new map can assign a new bot ID.
