# How the radio talks (spec v2.6 3)

Lines live in `data/comms/banks/*.tres`, one `CommsEvent` per thing that can
happen. After any change: `godot --headless --path . --script tools/sam_render.gd`,
import, `python3 tools/asset_policy.py --write`. `tests/unit/test_comms.gd`
checks the rules marked *.

## Who speaks

| Voice | Who | How |
|---|---|---|
| operator (CONTROL) | the officer who has the whole map | short, dry, says what to do; a little humour when nothing happens |
| system (SYSTEM) | the mech's own computer | states the fault, then the remedy; no feelings |
| mechanic (MECHANIC) | the one who has to repair it all | talks about the machine as about an animal |
| evac (EVAC CONTROL) | leads the convoys | tired, polite, wants time |
| rival (their callsign) | the enemy pilot | taunts, remembers the last meeting |
| ally (their callsign) | support crews | brief; aircraft crews eject, drone crews lose the picture |
| terminal (TERMINAL) | the command post's computer | deadpan |

## Rules

1. The pilot knows what the glass shows. Say what it does not: what comes next, what to do, what it means.
2. Up to 12 words for warnings, 16 for the rest. Anything longer than 8 words that can come in a hot fight gets a short variant (`text ~short`)*.
3. The first word carries the news: "Tail! Get back." not "You should watch out for its tail."
4. Six variants for what happens often, three for what is rare, never fewer than two*. No two begin alike.
5. Never*: the dead or the hurt, an enemy's health or a share of it, slowed time, small enemies, the coast, names of real software.
6. A fact goes in braces: `{monster} {part} {distance} {weather} {support} {callsign} {component} {category} {count}`. A line whose fact is missing is not said.
7. Conditions choose, not the text: `?time=night,dusk`, `?mission=evacuation`, `?met=1`.
8. SAM's ear: plain words, few names, no abbreviations beyond EMP; the comma is a breath. A word it gets wrong goes to `words` in `data/voice/voices.tres`*.

## How much

One voice at a time. Critical cuts in, warning waits up to its `patience`, tactical
needs a gap, flavor needs silence, a budget and a calm fight (`data/comms/comms.tres`).
The Radio chatter setting stretches the gaps and the budget.
