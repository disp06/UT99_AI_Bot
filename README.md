# VIX • Adaptive Duelist for UT99

One extra Godlike opponent for practice matches. VIX learns offline and uses one career profile across maps. Based on the supplied SuperAiBotz and SuperAiBotzDebug design.

## Play

1. Close UT99. Extract the VixBot-UT99 build artifact into your UT99 folder so System contains VixBot.u and VixBot.int. From source on Windows, extract outside the game, double-click Build.bat and enter the game folder. This uses System/ucc.exe, saves previous builds as .bak files and leaves UnrealTournament.ini alone.
2. Start a Practice Session in Deathmatch. Set the normal bot count to zero for a duel, leave a free slot, disable Auto Adjust Skill for consistent comparisons and select **VIX - Adaptive Duelist**. Leave SuperAiBotz and its debug companion disabled.
3. Enter the arena. After the countdown VIX requests a new bot slot. Open the console and type `mutate vix`. Close the console to see the panel. To bind the menu to an unused key, for example F8, enter `set input F8 mutate vix`.

| Command | Result |
| --- | --- |
| mutate vix | Cycle match and career stats, habits, closed |
| mutate vix habits | Show human behavior by distance |
| mutate vix debug | Toggle six recent events and log tracing, local player or admin only |
| mutate vix off | Hide the local panel. Toggle debug separately to stop logs. |

For a server, add `?mutator=VixBot.VixArena` to the map URL. Remote players receive console messages. The HUD runs on the local game or listen host. Debug logs can contain display names. Remote admins can toggle the server trace. Stock server population management can retire surplus bots on death. VIX retries after a free slot appears. Use practice mode for a stable duel. Rated ladder play is disabled.

## How it works

The original code allocated brains across the pawn list and applied danger penalties to shared path nodes. This version tracks only the newly assigned player ID and keeps a direct pawn reference. It never writes shared path costs, weapon ratings or other bots' parameters. UT99 still controls navigation, firing and team assignment.

* A visible, living human enemy is sampled five times per game second. No teammates, spectators, waiting players, disconnected pawns, ordinary bots or unrelated fights train VIX.
* Close is below 550 Unreal units, mid is 550 to below 1400, and long begins at 1400. Each band tracks airborne time, active dodge time, sideways speed and signed closing speed. Rush is positive when approaching. Falling can also count as airtime.
* The first 120 samples form an average. Subsequent samples receive 1/120 weight. Confidence reaches full strength after 40 samples per band. Once per second VIX adjusts jump tendency, strafing and combat style.
* Each band remembers up to 16 weapon classes. Human usage guides imitation and human duel wins and losses update a bounded preference with 15% new evidence. The equipped weapon at scoring time is a proxy, so delayed projectiles can be misattributed. UT chooses the final weapon from available options. No scripted position copying or neural network training.
* Damage totals reflect the damage hook, before any subsequent health or armor changes. K/D excludes bots and suicides. A match counts once after human contact. VixMemory.ini in the active UT configuration directory saves on duel frags, every 20 seconds when dirty and at game end. Close UT and rename this file to reset or back it up. Old multi-bot profiles are deliberately excluded.

## Aggressive movement update

Keep your existing VixMemory.ini. VIX starts with 80% attack style. Positive human closing speed raises this toward 100% in each range band. Backpedaling can bring it back to baseline. The signed Rush column still shows both directions. The new approach history begins with the first human encounter after upgrading.

During visible human fights VIX can launch a forward dodge beyond 550 units or a lateral dodge on either side. Each uses 1.5 times ground speed, keeps perpendicular momentum and adds 160 vertical speed. Observed human dodging and strafing shorten the cooldown and encourage side dodges. VIX checks clearance and landing support and skips these bursts on lifts, in low gravity, in water and during airborne movement. Stock bot navigation and reflexes remain active.

The first panel shows attack style and scripted dodges this match / career. The attack value is a style setting, not a probability. Debug logs show direction and range. CareerBursts minus PursuitBursts gives the lifetime sideways total. For a test, fight in an open, level area, then close to within 550 units. Look for forward and side events at range and only side events up close. Native bot dodges are excluded from these counters.

## Verification checklist

Play a duel, strafe and jump for 30 seconds, then inspect the habits page. Move to long range and switch weapons. Check that the samples move to that band. Change maps and verify that career counts persist and match counts restart. Add two ordinary bots and spectate. Check that VIX fighting them leaves human counters unchanged. Try friendly fire in team mode and check the same exclusion. Test a remote non-admin and confirm debug stays off. The automated server startup check does not exercise human input or rendering.
