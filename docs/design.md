# Design

How a Body senses, decides, moves and learns, part by part. Names in `code` are functions and constants in
`lua/tw2/`. Where a number is called a guess, it was chosen by hand and is open to tuning.

## Overview of a decision

### Outputs

15, and nothing else, all things a being in Garry's Mod can do: walk or run to a seen being, prop or spot (6,
precision); walk or run down a way, or run from danger (3, speed); take or push a prop; use a device; drop;
stay; voice. No output has a purpose. Outputs are held, like keys: the legs hold one (going to something,
going down a way, taking, pushing, using; "stay" lets go) and stays on until the Body switches it off or
replaces it. Voice and drop happen once.

### Thinking

In steps, never closer together than its reaction time and `tw2_think_min`, nor than the real server time its
last step took (all it thought through) divided by `Core.BUDGET` (1% of a second per second, a guess): heavy
thinking makes it slower. Every step is one decision in two layers (`Core.Decide`): the mind weighs what
matters now (see Mind), the body weighs everything it could do against that and does what serves it best (see
Body). What its legs already do is always among the options, and nothing gives it a bonus: it keeps going
because changing costs something real and its grades are uncertain.

**Switching is weighed**: a new move costs the seconds the legs are measured to lose getting under way on one
(`Legs.SwitchLoss`: time not covered at the pace asked in a step that began with a new move, less the braking
already charged, against a step that kept its move; shared, since every Body has the same legs), as `Switch /
(Core.LAG_S + Switch)` of every priority, survival included.

**Its judging error is weighed**: each Body measures how much the grade of what it holds changes from step to
step while its mind has not thought again, against how spread its options' grades are (`Core.Sure`), and
another option's gain over what it holds counts only as far as it can tell that gain from its own error. A
known cost counts in full; an uncertain gain counts by how sure it is. So it changes the moment something
serves clearly better, and stops flipping between near-twins (two ways a few degrees apart), which a fixed
bonus used to prevent.

**The best of many is high by luck**: with a dozen options each graded with that same error, the luckiest
leads what it holds most steps with nothing real behind it, so a rival's lead counts only beyond what luck
alone gives the best of the rest (`Core.Fit`: the square root of noise x 2 ln(n - 1)). Without it a Body under
fire broke off its course every step or two (5-7 switches in its last 10 s) and died in the open. Getting
under way takes time, and time spent turning serves nothing else: every option that sets the legs going knows
how long it would lose getting under way: the time to brake away the part of its velocity that does not
already carry it the new way (`Act.Momentum`), and loses `Turn / (Core.LAG_S + Turn)` of the weight on every
priority but survival (`LAG_S` 2 s, a guess; survival counts turning in its own cost).

Carrying on, speeding up or starting from rest cost nothing (counting the speeding up too taught it that
running is dear, and it walked in the open more); turning aside or back at a run costs about a fifth, so it no
longer reverses mid-stride for a place hardly better behind it (before this, one new move in five turned a
running Body back). Something startling brings the next step sooner; it never cuts what the Body is doing.
Each step is judged and teaches it about everything it held through it and about the priorities it put first,
as if kept up for one act's length and in proportion to how long the step really was.

It remembers its last `tw2_step_memory` steps and what mattered most in each.

**A slow mind**: the mind thinks only every `tw2_mind_s` seconds (default 2, a guess; a wound wakes it at
once), and the body acts on its last thought in between, so many Bodies scale and each thought has to keep
serving on its own. A thought is a directive: the priorities, and when it knows of an enemy or remembers a
wound, its knowledge of escape, a **map of the ways out** (`Act.EscapeMap`): for each of 16 headings, how
dangerous running that way would be (how seen it expects to be at four points down the way, from every place
it guesses an enemy could look from; `Core.Endangered`), each raised by how often the body reported being seen
or hurt moving that way since the last thought.

Every step the body prices its options with that map (`Core.MapAt`, the heading to each) and what it senses
live where each option leaves it, and running from danger keeps to the least dangerous heading on the map that
is open where it stands now, every half second: the mind sets the direction, the body finds its way round what
blocks it, and tells the mind what it saw.

### Mind

Holds needs, never verbs (`Core.Priorities`): a queue of the five it may pursue.

**Survive**, its first goal in life: worth the danger it stands in times how much escape weighs
(`Core.Urgency`), plus the harm it has learned to fear in situations like this (`Core.LIFE_W`).

**Socialize**, **explore**, **tinker** and **rest**: each worth the net change the Judge has rated it bringing
in situations like this (learned, as weights over the Body's own context), Boredom pulling toward change when
stagnant and away from it when on fire, less the harm pursuing it brought in situations like this (learned per
need, from the wounds that came while it held attention, by its share; `Core.LIFE_W` as for survival). Every
need is offered fairly: nothing makes it lean on survival but what pursuing the rest has cost it, and after a
few wounded steps in danger the rest are not worth it there (a test: survival's share 0.94 fresh, 0.99 after
6-8 wounded steps).

A need with pull joins the back of the queue; one whose pull is spent is satisfied and leaves; one 1.5 times
stronger than the need ahead of it (`Core.OVERTAKE`, a guess) takes its place. There is no limit on how many
it holds, but its attention is one whole shared among them (each by its pull, halved for each place back), so
grabbing for everything leaves little for each. Needs worth less than that whole in all take only what they
are worth and leave the rest idle, so a faint fear with no rival stays faint.

When no need is worth anything it holds none (`Core.Leading`: "content", also shown whenever idle attention
outweighs every need), and the body weighs each act by what it is worth in itself, by the same measure
(`Core.Worth`), and by what it costs: on fire it settles, it still spares its kind, and it slips out of sight
when it is in plain view, until boredom or danger gives it a want. A quiet moment spent wanting nothing
teaches every need that no harm came, so a Body hurt out of all its wants gets them back.

In a test: survival 0.00 of the attention calm, 0.99 in modest danger. It also keeps, for every output, a
learned guess of the Judge's verdict, the change and the harm it brings, which the body uses to measure. Every
Body starts with small, different wrong guesses.

### Body

Chooses the verbs (`Act.Measure`, `Core.Scores`, `Core.Fit`): it measures how well each thing it could do
serves each priority.

**Survive**: less the harm it expects there and the danger it would leave it in (see Escape).

**Socialize**: what it does for its company (`Act.Social`).

**Explore**: how new the place it leaves it is (the Judge's own visit count).

**Tinker**: the Judge's verdict it expects (net change to the world and its kind, harm to its kind against
it).

**Rest**: how still it keeps (standing 1, running 0). Each measure is spread to 0..1 across the options,
weighed by the mind's weights, and summed; the best wins (a softmax at 0.05). A word or a drop leaves the legs
doing what they do, so it is measured with them and wins only by what it adds. Survival is scored from the
safest option against how far the middle option is from it (safest 1, middle 0, worse down to -1), so one far
deadlier path cannot flatten the others and danger every option shares cancels out.

The debug-2 line also prints the danger of the chosen, safest, middle and worst options.

### Judge

No table and no seed: one measurement, the **net change** a Body made in a step, in Garry's Mod
(`Core.Verdict`).

**World**: every prop or device it touched (pushed, carried, dropped, used) counts for how far it ended up
from where it was, by mass (`Core.Moved`; a thing broken counts in full); there and back again is nothing.

**Kin**: what other Bodies felt of it, its words as each one heard them (never dulled: friends never tire of
each other, so they can yap forever), its touch, and every time another Body turned what it does toward it
(went to it, away from it, looked at it); this counts `Core.KIN` (3) times the world.

**Harm to its kind** (damage it did, by itself or with a thing it moved) counts against it, `Core.KIN_HARM`
(10) per 100 damage: killing one outweighs everything. Senses (wounds, gazes, gunfire, rounds passing close,
blasts, violence, deaths, voices, touch, a flashlight in the face, something rushing at it) are warnings and
change, never wanted in themselves. All weights are guesses.

### Repetition

The Judge measures net change, so going back and forth earns nothing: what wears thin is what the world stops
changing from, not a rule. Words to friends never wear thin. The same sensation again (a touch, gunfire) is
felt less, as much less as it remembers feeling it (Memory).

## State

### Sliders

Four, and nothing else.

**Health**, above all: staying alive is the mind's first priority (see Mind).

**Danger**: the harm it expects, which it keeps at zero.

**Want**: the Judge's verdict on each step, the net change it made (see Judge).

**Boredom**: from on fire to stagnant (see below).

### Boredom

One slider, from on fire (everything changing) to stagnant (nothing changing): the change the Judge sees in
the whole system. Contact with other beings counts above all, and grows with how many take part (every voice
heard, everyone its own voice reaches, a gaze it meets, a touch; a little for company near); new ground counts
a little, less each time a place is seen again; moving about hardly counts. Nothing changing, it goes from on
fire to stagnant in 30 s; a couple of seconds of talking with someone takes it from stagnant to on fire, ten
seconds walking known ground barely moves it.

It costs nothing (no speed, reaction or health effect): the mind steers it toward the middle, so when stagnant
it does something (mostly seeks others: it learns that they cure it) and when on fire it does nothing much.

### Wounds

Any wound, however small, sets it on fire (Boredom to zero) and makes escape weigh more (see Escape).

**An injury stays with the body**: it does not heal on its own (`tw2_heal`, default 0); only a health kit
heals it (kit 25, vial 10), one at its feet picked up as it passes, as a player's is: one it walks over or one
a player drops or pushes into it. No output aims at a kit, so nothing seeks one. While hurt it moves slower
and reacts slower in proportion to the health it lacks (pace 0.7 and reaction 0.63 s at half health, pace 0.4
and reaction 1 s at none; `Core.Condition`), which every option that prices time already counts.

A wound teaches the share of the life it had left that it took (`Core.WoundShare`: a 3 hp graze is 0.03 at
full health, 0.15 at 20 hp, a killing blow 1). An injury multiplies how much a threat matters (`Core.Urgency`)
and is no threat itself: with nothing threatening it, a hurt Body is slow and cautious, not afraid: being seen
costs it more the worse it is hurt (`Core.Fit`: up to 5x at no health, the same factor an injury puts on a
threat), so cover is worth more to it whatever it is doing.

Only wounds kill. The overlay shows `hurt` from half health down. A Body carries a physics shadow so that
weapons which need a physics object (ACF rounds) can hit it.

### Memory

A log in streams, one per kind of event (who hurt it and the line the round came in on, what watched it, what
it heard and from where, the danger it felt), each its last `tw2_events` entries (default 3). A step in which
nothing of a kind happened adds a quiet entry to that stream, so a wound is forgotten after that many unharmed
steps, or sooner when newer wounds push it out; while remembered it counts in full, so whoever hurt it is too
close until it is out of mind. Its own steps (what it chose and why, how much of each sensation) are kept
apart, its last `tw2_step_memory`, and weighed by `Core.RECALL` ^ age where they teach.

No memory has a clock.

### Context

19 numbers it chooses in: its danger (recent alarm), how much it is looked at and could be, hurt, boredom,
company, shelter, holding, plus what it sees of the target.

## Senses and other beings

### Sensors

A Body is its sensors: a gaze cone (each Body its own width), a head that turns within limits (about 80
degrees each way, 60 up and down) at its own speed, and ears. It sees only what is clear in its own gaze.

**The eyes are their own**, not the mind's: all they want is to know as much as can be known. Every 0.25 s
they turn to what looking at would tell it the most it does not know (`Core.Glance`: how much it matters times
how long since it was last clear in view, up to 10 s): every place an enemy might be looking from, the beings
it knows of, where it heard gunfire, where its legs are taking it, and 8 directions all around (`Act.Eyes`).
The head turns, and the body too when the head is not enough, moving or not (a glance it could not finish held
the eyes on a place they never reached).

**The facing belongs to the eyes; the legs never turn it.** It runs any way at full speed while it looks
another (the ground moves it in world space; the path follower's own turn is put back), its run animation
blends toward the way it goes (`move_yaw`), and with nothing to look at it faces the way it is going. What it
hears (gunfire, rounds passing, blasts, voices, wounds, deaths) leaves the place it came from as somewhere to
go, and for gunfire somewhere for the eyes. The sensor values are assumptions, not measurements.

### Perception

Through its gaze: up to 3 things it believes are watching it, up to 5 more beings, 4 loose props and 3 doors
or buttons, and 6 spots around where it is looking, plus places it heard something come from. For each it
notices whether it is near, higher or lower, moving, roofed, covered (how unseen it expects to be there),
heard (spots), how much that being is looking at it, and how it has come to feel about it (beings).

### Being looked at

It assumes everything sees the way it does. Every gaze it can see is read through its own sensors: how much it
expects to be in that gaze now (its own cone around the other's eyes, or a gun's barrel), and how much the
other could bring it into view by turning as far as its own head can (from the other's body, or for a gun from
the barrel, which is all a gun shows). A hostile is not limited so: it wants to find the Body and turns as far
as it takes, so only walls and distance hide the Body from one (a place it merely was not facing used to count
as cover).

A gaze turning onto it startles it in proportion. Nothing says which gazes matter: that is learned. A gaze on
it that is not its kind's is remembered in the step it lives (like wounds and gunfire): while it remembers,
what watched it and has hurt it is still guessed to be watching from where it was last seen, though its eyes
have turned away. A watcher is a threat only for the wounds it is remembered to have dealt: a stranger's gaze,
however close, is no danger until it hurts.

### Hearing harm

A death cry or a pain cry nearby (any living thing hurt) is felt by the Judge, more the closer it is. It
teaches no fear: a Body learns fear only from its own wounds.

### Belief

Every being or gun a Body models (`me.Models`) carries what the Body believes it sees with. At first that is
the Body's own sensors, copied: it simulates itself onto the other. Being watched, exposure, cover and guessed
eyes are all read through that belief (`Judge.Belief`). When the other strikes something (the Body, or a being
the Body sees struck) in a way the belief cannot explain, the belief grows by what would have allowed it
(`Core.Surprise`): facing its victim as it struck, it must turn farther than believed from where it last
faced, so its reach grows (up to all the way round); not facing it, it must see wider, so its cone grows (up
to all-round vision).

From then on it is judged by what it is believed able to do. Friends are never in question.

### Other minds

It matches itself onto every being it can see: it notes each move the other makes and what else it could have
done, works out which of its own motives (wanting the Body near, wanting the threat near, wanting company,
holding still) would explain them, and predicts the next. It then weighs its own options by what they do to
the other's prospects: it helps those whose goals align with its own (and leaves them the cover they are
headed for), counters those whose do not, weighted by what they appear able to do (unarmed, armed, a gun), and
does some of both while it cannot tell.

`tw2_mind_history` and `tw2_mind_adjust` set how much it remembers of each and how often it may change its
mind.

### Friends

Bodies are all friends and have no way to dislike each other. Toward another Body a bond can only grow;
another Body is never a threat (even when something it moved hurts), its gaze is contact and never an enemy's
eyes, its running up is never an alarm, and in reading its motives it is always aligned, so it is helped and
never countered. Hurting a friend counts against the Body that did it.

## Survival

### Life first

For every output it also learns the harm it brings in each situation. A wound lands where the Body is, not on
what it is doing, so every harm lesson goes to one sense of danger common to all outputs (`Core.DANGER_SHARE`
1): one wound in the open under fire makes everything there look dangerous, an untried output is not assumed
safe, and what kept it unhurt (cover) stands out, while no output takes the blame for being what it was doing
when it was hit. A wound teaches the moment it lands, about the situation it lands in (in sights or not,
covered or not); fear is learned in one go, and getting through a moment in sights unhurt is learned fast too.

Nothing tells it what to do when looked at: it learns what kept it unhurt.

### Danger

The Judge feels danger as harm, every moment: being where an enemy might find it. Ways out and company do not
lower it: a clear shot is as deadly in the open or in a crowd, and getting away is priced by escape (see
Escape) and the legs' routes. The Body guesses where an enemy could be looking from using only what it knows:
the eyes of what it sees watching it (each weighing more for every wound it still remembers taking from it),
the line each round that hit it came in on (back to the first wall a shot could not pass), and where it heard
gunfire.

**Before it has met any enemy it still expects some** (`Traits.Wary`, 0.25-1 per Body: how many enemies it
believes are out there unseen). An unseen enemy could be anywhere, so how seen a place is by one is how far
sightlines run from that place itself along eight headings (`Core.Unseen`): each heading holds wary / 8 of
them, a heading cut short by a wall within 256 units holds none, and the rest see the place as any watcher
would from that far. A place's sightlines are kept 5 s and shared by every Body.

This makes a place less covered (it is not a guess the Body must look at or flee from): judged from where the
Body stands instead, a place stopped being hidden the moment it was reached, and fed into urgency it put every
calm Body to flight.

**Cover is a sightline blocker**: every option pays for being seen where it leaves the Body (`c.Seen`, 1 less
its cover), in every need, as it pays for turning (`Core.Fit`), so a calm Body socializes, rests and explores
where sightlines are blocked without learning that walls are good. Eyes reach far (`Core.SeenAt`: half at
40000 units). What sees it can hurt it in full within the reach it is believed to have, at least as far as it
is from the Body now (it is reaching the Body from there) and as far as it has been seen to strike (`m.Range`,
part of the belief); beyond that reach harm fades as (reach / distance)² (`Core.HitAt`).

So getting out past what a gun has shown it can reach counts as well as cover, in proportion to the fight.
Nothing tells the mind that cover or company is good: it sees how covered each place is from those guessed
eyes, and learns what to do about it from what it felt.

**Exposure is whether anything sees it** (`Core.Exposure`): each guess is a place eyes may be, its weight how
many, and the place is unseen by all of them exp(-sum of weight x seen). One pair of eyes that sees it is
enough, and a guess that cannot see it never makes it safer (it used to be an average, so a hostile in full
view among a dozen weaker guesses read as cover).

### Escape

What getting out of danger makes each option worth (`Act.Escape`): the danger it would leave the Body in over
the next 3 s (`Core.EscapeCost`), from the danger where it stands to the danger where the option takes it, as
fast as its legs get it there (turning onto a new heading costs the time its acceleration needs), weighted
heavily always and more as health runs low or falls fast (`Core.Urgency`: 20, up to 5x at no health, more for
the share of its life lately taken). A moving target is harder to hit (`Core.Dodged`: 30% at a full run, a
guess), so with nowhere safer to reach, running is still better than standing, the best alternative to no
alternative; cover that cuts the danger more still wins.

A wound means it has been found, so where it stands it counts as found for as long as the wound is remembered.
Pace teaches no harm of its own, so it runs because running is worth the most; nothing is ruled out. Whenever
it knows of an enemy, running from danger is among its options, judged where it would get to; running to a
being or a thing is judged where that is now, so running up to the shooter costs what standing beside the
shooter costs. With no enemy known and no wound remembered, escape weighs nothing and it lives by its other
priorities.

How surely a shot lands is the share of the shooter's view the Body fills (`Core.CrossSection`): a tenth of
the screen is all but certain death (0.99, about 88 units off), about a third at 300 units, 4% at 900; so
being big on an enemy's screen is never worth it, and the way to a place is priced as the mind last judged
running that heading (its map of the ways out, see Thinking), so running past a shooter costs more than
standing. Urgency scales with how surely it believes something threatens it (summed guess weight, at most 1,
or its remembered wound), so a faint memory far off barely moves it.

Fear is each Body's own: it learns only from its own wounds (nothing is learned by watching others), and every
step that ends unharmed teaches that no harm came, so fear fades while it stays unharmed.

### Ways out

How open a place is (`Act.Routes`, `Core.Routes`): the share of 8 directions a Body could keep going 400 units
or more from it. The mind sees it where it stands and wherever it could go (context `routes`). The Judge's
danger is the chance of being found (seen from the guessed eyes, or found anyway since searchers move) times
what being found costs; ways out do not change it, since getting away is already priced by how long escape
takes (`Core.EscapeCost`) and the route the legs take.

How open a place is stays in its context, for whatever the mind learns of it.

## Movement

### Legs

Two ways of moving; the mind only gives the general idea.

**Precision** goes to a place: a spot, a prop, or a place beside a being, kept in that being's own frame, so
it walks with the being as it moves and turns.

**Speed** sets off along a heading, any angle at all, and keeps going that way for as long as it is held,
finding its own way: each second, or on reaching where it steered, it looks down a fan of headings around the
direction (body-sized hull traces, `Act.Clear`) and steers down the most open one, the straighter the better.
Each step offers 8 headings, evenly spread and turned by a fresh random amount (so every heading comes up),
plus the heading it is on, exactly; each is seen as one place, as far as a run would get it in 3 s (or as far
as it is clear), walking or running alike, since walking only gets there later; with how covered and how open
that place is.

**Running from danger** (`run_from:danger`) is the vague one: the mind says only "away", and every 0.5 s the
legs turn it away from everything that threatens it now (every place an enemy might be looking from: eyes on
it, whoever hurt it, the lines rounds came in on, gunfire heard), the nearer and the more it hurt the more
(`Core.Away`), down the most open heading near that way; with the mind's map of the ways out it takes the open
heading on the map that costs least over the next 3 s: its danger once on it, and the danger of the way it
runs now for as long as braking onto it takes (`Core.EscapeCost`), so it holds its line unless another way is
worth the turn.

Running to a being follows the being wherever it goes.

**Getting there** is the legs' own (`sv_legs.lua`): the rest of the Body only says where and how fast. Routes
are navmesh A* that read the world: a stretch in sight of a place it believes an enemy might be looking from
costs up to 5 times its length (by the share of those places that see into it, three at most, shared between
Bodies for a second), a climb that needs a jump costs half again, and **every stretch costs the time the legs
have lost on it before** (`Legs.Links`, by navmesh link, or one area to itself for a snag inside it, shared by
every Body): at each watchdog check the stretch it is on is charged the seconds just lost there (time passed
less ground covered at the pace asked, `Core.StretchLost`); with no progress it keeps all it had, so a stretch
that cannot be crossed grows dearer every try, and with progress it keeps half (a guess), so a cleared snag
fades.

Ladders and climbs too high to jump are no longer refused: they are tried, and priced by what trying cost. A
Body takes fall damage as a player does by default (10 hp for landing faster than 526.5 u/s, about a 231 u
drop at normal gravity, whatever the height; `Core.FallWound`), so a drop that would hurt costs as much as a
stretch seen by its share of the life the Body has left (`Core.DropShare`): little to a healthy Body, a lot to
a hurt one. Only a drop that would kill it is no way at all, and the straight walker without a navmesh stops
short only of that.

A route is kept until its goal moves a third of the way to it (at least 100 units), it breaks, or 3 s pass,
and a new plan is then weighed against the route it has: the old one by what the rest of it costs
(exposure-weighted and with the time lost on each stretch, as the plan is) plus the way from its end to the
new goal, the new one by its own cost plus the ground lost braking onto it. It takes the cheaper (a plan in
seven used to turn a running Body back, and every one stopped it to turn).

A watchdog checks progress every 1.5 s and **chooses a move for the next stretch by what each move has cost**:
press on, plan again, jump and step aside, back off, or make for a neighbouring navmesh area. Each is priced
separately for checks where the Body was moving and checks where it was stuck (moving under 24 units while
meaning to go, or three checks in a row without closing on a goal that stays put): the seconds the next
stretch lost getting where it means to go (time passed less how much nearer it got, or less the ground covered
when the goal itself moved), plus half the price of the move that came after, so a move that only leads back
into the same snag is dear (`Legs.Unstick`, shared by every Body).

It draws each price from its measured mean and spread and takes the cheapest (`Core.Cheapest`), so untried and
uncertain moves get tried and proven ones get used; nothing is laid down in order, and pressing on has to earn
its place like the rest. With no navmesh it goes straight and stops short of a drop that would kill. All these
numbers are guesses.

## Factions

The model a Body wears decides how the base game's NPCs treat it. `lua/tw2/sv_factions.lua` is one table of
data: which model paths belong to which side (`MODELS`: group03 and the HL2 rebels are `rebel`, police and
Combine models are `combine`, group01/02 are `citizen`, zombies are `creature`), which NPC classes belong to
which side (`CLASSES`, read from the NPC's own `Classify()`, so addon NPCs that use the HL2 classes count
too), and how an NPC of each side treats a Body of each side (`TREATS`, after the HL2 defaults: Combine hate
rebels and leave citizens alone, rebels hate Combine, creatures hate every human side). Each pair is told to
the NPC with `AddEntityRelationship`, at a Body's spawn, at every NPC's spawn, and within a second of a Body's
model changing (by any tool or addon). A NextBot's own `Classify` is not read by NPCs (headless probe:
`Disposition` stayed `D_NU` for Combine, metrocops, citizens, zombies and antlions whatever it returned), so
the relationship has to be told. A model set before `Spawn` is kept; otherwise `tw2_faction` picks.

NPCs are dangerous in the world, not in a Body's head: `tw2_npc_damage`, `tw2_npc_proficiency` and
`tw2_npc_sight` set what an NPC can do to a Body, and the old game comes back with all three at their neutral
values (1, -1, 0) and `tw2_heal 0.05`.

**Whether something is hostile is known, not learned** (`Judge.Hostile`): an NPC is hostile exactly when its
own relationship to the Body is hate (`D_HT`, from the model the Body wears), a player when
`tw2_player_hostile` is on, its own kind and anything else never. A hostile watching it, or one it can see, is
a place an enemy is looking from before any wound; a hostile is fully opposed in its reading of other minds,
and nothing else is ever countered. A hostile in sight, and for as long as it remembers seeing it (the
"hostile" memory stream), is also a wound to come (`Core.Foreseen`): it wants to harm the Body, so what it can
do it likely will, its capability (armed 1, a gun 3, bare hands 0.2) times `Core.HOSTILE_HP` (25) as a share
of the life the Body has left. That adds to its urgency as a wound just taken would, so an unharmed Body
seeing an armed hostile weighs escape 60 instead of 20, and a Body at 25 hp seeing one weighs it as a whole
life lost. What to do about it is still learned. An NPC that hates it shoots it, the wound marks the NPC as a
threat, and everything else follows from the Body's own values: being seen costs, cover from the one that hurt
it is worth more, its belief of what the NPC can see grows when the NPC does what it could not explain, and
its fear fades over unharmed steps. A Body also carries the `FL_OBJECT` flag, without which HL2 NPCs never
notice it, and HL2 NPCs only fight while a player is on the server.
