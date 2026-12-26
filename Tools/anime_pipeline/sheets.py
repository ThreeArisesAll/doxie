import sys
from concurrent.futures import ThreadPoolExecutor
from generate import generate, style
from roster import RAW_V2, IDS, refs

GRID = (
    "Make ONE sprite sheet of EXACTLY six isolated drawings in an invisible uniform "
    "THREE columns by TWO rows grid. Each square cell has ONE entire character centered, "
    "filling about 76% of the cell height, with generous empty transparent gutters and outer margins. "
    "Every extremity, weapon, tail, ear, fan, scroll, and effect stays strictly inside its own cell. "
    "NEVER draw borders, grid lines, cell numbers, labels, letters, logos, ground shadows, or cast shadows. "
    "Consistent head size and character proportions across all 6 cells. "
)

# Per-character canonical visual locks (strictly aligned with 42-dongman-design SSOT)
LOCKS = {
    "workercat": (
        "S1 biped mackerel tabby cat, massive dry lightning-struck 360-degree explosive dandelion bedhead "
        "nearly burying tiny folded ears, #C7BCB0 tips #87796A base #2A2521 tabby stripes. "
        "Absolute 0.1%-battery dead-inside exhaustion, flat heavy horizontal eyelids covering two-thirds of dull "
        "olive-amber #8D835B eyes, deep slate eye bags, flat shut mouth. NO smile, NO smirk, NO angry brow. "
        "100% BARE STRIPED FUR ONLY — ZERO clothes, ZERO shirt, ZERO pants — wearing ONLY a crooked slim matte navy "
        "#1E3354 lanyard with tiny silver clip and 100% blank pure white vertical ID badge. "
        "One huge fluffy striped bottle-brush tail. Strictly 2 furry arms (4 toes per paw) and 2 legs. "
        "Keep outer fur tufts compact enough to stay crisp at small desktop size."
    ),
    "dafeiyu": (
        "DeepSeek (Dafeiyu), 2.8-head chibi anime girl: starry-blue to ice-cyan gradient high ponytail with silver hairpin "
        "and expressive curved top ahoge, WHITE whale-fin ears (NOT elf ears), ONE single long blue gradient whale tail. "
        "White and ocean-blue wave-patterned martial-minimalist tunic with dark blue safety shorts (NO frilly maid apron). "
        "On character's OWN RIGHT hip (viewer's left when facing front): white-sheathed straight sword AND green bamboo-leaf rice ball hanging together; "
        "on character's OWN LEFT hip (viewer's right when facing front): only a deep blue tassel. Cool sleepy genius expression."
    ),
    "doubao": (
        "Doubao, 2.8-head chibi anime girl: crisp side-parted dark chestnut short bob hair (no animal ears), warm bright eyes, "
        "cream-white bamboo-cloud wide-sleeve agile martial robe-dress with crimson-red neck scarf and dark crimson brocade waist sash "
        "with long hanging tassels, dark brown wrist guards and boots. Lively warm-hearted martial heroine vibe. "
        "Keep hands empty except in the specific steamed-bun pose noted below."
    ),
    "claude": (
        "Claude (Fable), 2.8-head chibi anime girl: long wavy burnt-orange hair, warm amber disciplined eyes, "
        "100% ZERO GLASSES OR EYEWEAR, orange 12-petal chrysanthemum flower ornament pinned at character's OWN LEFT temple "
        "(viewer's right when facing front, viewer's left when seen from behind!). "
        "Black-and-orange chrysanthemum-trimmed martial cloak and tunic with dark safety shorts. "
        "STRICTLY: black-sheathed single katana with orange sealing cord on character's OWN LEFT hip, "
        "and ONE glowing jade-green gourd on character's OWN RIGHT hip (NEVER swap sides!). NO book."
    ),
    "qwen": (
        "Qwen, 2.8-head chibi anime girl: long pale periwinkle-lavender hair with side braid, "
        "navy-blue gold-rimmed mini top hat tilted strictly on character's OWN LEFT crown (viewer's right from front, viewer's left from back). "
        "Deep navy-and-white swallowtail scholar tunic with golden ginkgo leaf motifs, visible navy flat safety shorts, "
        "golden thigh ring on own left leg, over-knee boots. Holds ornate 27-rib navy-gold folding iron fan in character's OWN RIGHT hand."
    ),
    "gpt": (
        "GPT White Dragon Maiden, 2.8-head chibi anime girl: long silver-white hair, curved segmented white dragon horns, "
        "small folded white dragon wings on back, white dragon tail, gentle violet eyes. "
        "Pure white-and-gold trimmed martial-gown with six-petal knot emblem on chest and white-gold safety under-shorts, "
        "white-sheathed longsword at character's OWN LEFT hip. Gentle over-protective big-sister aura."
    ),
    "gemini": (
        "Gemini Star-Cat Maiden, 2.8-head chibi anime girl: wavy blue-purple starry hair, purple-black cat ears, "
        "heterochromia (magenta eye on viewer's left, golden-yellow eye on viewer's right in front view), "
        "glowing CONCAVE FOUR-POINTED STAR hairclip strictly on character's OWN LEFT ear (NO five-pointed stars!). "
        "Purple-black carbon-crystal battle dress with black safety shorts and fluffy purple-tipped cat tail. "
        "Weapon is ONLY black carbon-crystal concave four-pointed star shuriken — STRICTLY ZERO curved sword or saber!"
    ),
    "grok": (
        "Grok Night-Bat Maiden, 2.8-head chibi anime girl: cream-blonde corkscrew spiral twin-tails with black bat-wing ruby ornaments "
        "strictly at the twin-tail roots (NO demon horns on top of head!), SHARP CRIMSON-RED EYES (NOT blue eyes!) and playful small fang. "
        "Black-and-crimson gothic knee-length skirt with opaque dark safety shorts and dark tights, "
        "holding a dark-crimson European basket-hilt rapier in character's OWN RIGHT hand. Cheeky fencer attitude."
    ),
    "kimi": (
        "Kimi Moon-Prism Maiden, 2.8-head chibi anime girl: long straight silver-grey hair with subtle pale-cyan crescent moon mark on forehead, "
        "PAIR OF LONG SLENDER WHITE-JADE RABBIT EARS on top of head, fluffy small white rabbit pom-pom tail in back, "
        "moon-white and indigo wide-sleeve robe with indigo safety shorts, moon-prism clasp fastening a blank-ivory endless bamboo-slip scroll "
        "(ZERO writing or characters on scroll!). Quiet scholarly observer aura."
    ),
    "glm": (
        "GLM Fennec-Fox Blade Hunter, 2.8-head chibi anime girl: half-tied long black hair, HUGE wide black fennec-fox ears with white inner/tips, "
        "MASSIVE half-body-height fluffy black fox tail with bold white tip, plain dark sleeping eye-mask pushed up on forehead. "
        "Black-white-dark-gold crisp martial hunter tunic with black safety shorts, black-sheathed gold-trimmed curved saber at hip. "
        "Cool stoic deadpan bug-hunter expression."
    ),
}

# Completely bespoke 12-pose scripts per character (A = tiles 0..5, B = tiles 6..11).
# Notice: NO flipped tile-6 hacks — tile 5 and tile 6 are BOTH drawn from behind with genuinely alternating legs & preserved left/right landmarks!
POSES = {
    "workercat": (
        "Row 1 Col 1 (0 idle): Front 3/4 slumped lifeless standing pose, chin drooping toward blank white ID badge, arms hanging limp, paws flat on ground. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, exhausted sluggish drag-step, RIGHT foot shuffling forward, shoulders hunched, lanyard dangling down. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite step — LEFT foot stepping forward past right foot, hips shifted forward, tail trailing. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, sudden elite parkour vault burst! One front paw planted low pushing off like vaulting a desk, rear legs tucked high, lanyard flying back, face STILL completely dead-inside. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, airborne full parkour leap stride, opposite arms/legs swapped cleanly from 3, body low and aerodynamic, deadpan half-shut eyes. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, LEFT leg straight planted on ground, RIGHT paw lifted showing paw pad, navy lanyard strap across back of neck, fluffy tail curved slightly left.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen (DO NOT mirror 5 arbitrarily), RIGHT leg straight planted on ground, LEFT paw lifted showing paw pad, tail swinging slightly right, same head/back axis. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, ultra-low side Matrix power-slide skid brake! One leg extended forward braking hard, torso leaned way back close to ground, blank white badge flying forward horizontally. "
        "Row 1 Col 3 (8 sit): Front 3/4 exhausted slumped sit directly on buttocks on ground, two paws hugging blank white badge in lap, head nodding sleepily, tail curled beside hip (NOT under butt). "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, deadpan lazy LEFT paw slap downward onto desk surface right in front, shoulder dropped, clear contact palm on viewer-right. "
        "Row 2 Col 2 (10 tap_r): Dramatic heroic wide-stance lunge! RIGHT paw slamming straight down onto desk in a martial desk-slam shockwave posture, fur tufts bursting outward, lanyard flying, face STILL 0.1% deadpan! "
        "Row 2 Col 3 (11 crash): Comedic 0.1%-battery total shutdown collapse — head flopped sideways on chest, blank white badge flipped flat over belly, arms completely limp on floor, fluffy tail drooped flat."
    ),
    "dafeiyu": (
        "Row 1 Col 1 (0 idle): Front 3/4 calm lazy genius stance, top ahoge standing alert, white whale-fin ears perked, single blue whale tail gently curled beside feet, own right hip (viewer-left) showing white straight sword and bamboo-leaf rice ball. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, effortless light tip-toe step with RIGHT foot forward, whale tail lifted gracefully behind for balance, hands lightly tucked near sleeves. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite stride — LEFT foot clearly forward, right foot back, shoulders subtly rotated, whale tail undulating in opposite curve. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, streamlined hydro-glide dash leaning forward, whale-fin ears folded back smoothly, blue whale tail sweeping down to propel like a dolphin kick! "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, mid-glide skim stride with legs swapped cleanly, high ponytail and whale tail flowing in sleek parallel horizontal wave. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, high blue-cyan ponytail flowing, RIGHT leg planted, LEFT heel lifted, own-right sword and rice ball visible on viewer-RIGHT hip, whale tail curved left.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT leg planted, RIGHT heel lifted, high ponytail flowing, own-right sword and rice ball STILL strictly on viewer-RIGHT hip, whale tail curved right. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, water-brake stop! Whale tail flipped wide forward/down like a rudder scooping air to brake, both white whale-fin ears folded down over ears, feet braced together. "
        "Row 1 Col 3 (8 sit): Front 3/4 tidy side-sit on legs with single blue whale tail wrapped cleanly around outer side (NOT under legs), gazing serenely at her bamboo-leaf rice ball held in lap. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, holding a breath-control finger gesture with LEFT hand extended forward toward viewer-right, ahoge standing straight up! "
        "Row 2 Col 2 (10 tap_r): Front 3/4 dynamic whip-counter! RIGHT hand casually protecting the bamboo-leaf rice ball while her blue whale tail sweeps forward in a crisp water-slap strike toward viewer-right! "
        "Row 2 Col 3 (11 crash): Comedic overload sit — holding an opened EMPTY green bamboo leaf (rice ball gone!), deflated drooping ahoge, tiny white dizzy soul-puff beside cheek, sitting solidly on ground."
    ),
    "doubao": (
        "Row 1 Col 1 (0 idle): Front 3/4 bright friendly martial heroine stance, one hand on hip, other hand waving warmly, red scarf and long dark-crimson waist tassels clearly visible, empty hands. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, bouncy energetic walk, RIGHT boot forward, left arm swinging forward, red scarf tail trailing cleanly behind. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite bounce step, LEFT boot planted forward, right arm swinging forward, crimson waist tassel swinging forward across hip. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, enthusiastic martial sprint lifting wide sleeves to cut wind, knee driven high, red scarf streaming dynamically back. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, athletic airborne dash stride with legs and arms clearly swapped from 3, forward lean full of energy. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT boot planted, LEFT boot lifted showing sole, chestnut short bob hair, red scarf trailing left, dark-crimson waist tassels fluttering.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT boot planted, RIGHT boot lifted showing sole, red scarf still trailing cleanly in same wind direction (NOT mirrored!), waist tassels swinging right. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, grounded martial horse-stance scoop brake! Front boot planted firmly, waist sunk low, both wide sleeves scooping upward as if catching someone safely. "
        "Row 1 Col 3 (8 sit): Front 3/4 cheerful casual sit with one knee propped up, cradling a warm steaming white pleated baozi bun in both hands and blowing gently to cool it! "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, welcoming LEFT open-palm upward catch/greeting sweep toward viewer-right, bright grin, wide sleeve billowing. "
        "Row 2 Col 2 (10 tap_r): Front 3/4 solid martial RIGHT palm strike forward from rooted horse-stance, opposite fist chambered tight at waist, red scarf whipping forward! "
        "Row 2 Col 3 (11 crash): Comedic dropped-the-catch slump — sitting cross-legged with closed-eye deadpan pause, red scarf flopped comically right over top of her head, hands empty."
    ),
    "claude": (
        "Row 1 Col 1 (0 idle): Front 3/4 disciplined cool blade-master stance, ZERO glasses, orange chrysanthemum at OWN LEFT temple (viewer-right), thumb calmly adjusting hilt of black-sheathed katana on OWN LEFT hip, glowing jade gourd on OWN RIGHT hip (viewer-left). "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, measured crisp stride, RIGHT foot forward, left hand resting steadily on katana scabbard, cloak flowing neatly. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite measured stride, LEFT foot forward, right hand steadying the jade gourd at hip, facing strictly RIGHT (NEVER turning left!). "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, rapid iaijutsu-ready dash leaning low, RIGHT hand reaching across waist to grip katana hilt, black-orange cloak trailing sharp behind. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, full forward iai-dash stride with opposite legs swapped cleanly from 3, elbow cocked ready to draw. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT foot planted, LEFT sole lifted, orange chrysanthemum strictly on viewer-LEFT temple, black katana on viewer-LEFT hip, jade gourd on viewer-RIGHT hip!",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT foot planted, RIGHT sole lifted — orange chrysanthemum STILL strictly on viewer-LEFT temple, katana STILL on viewer-LEFT hip, jade gourd STILL on viewer-RIGHT hip! "
        "Row 1 Col 2 (7 brake): Facing RIGHT, razor-sharp samurai halt! Front foot planted solidly, thumb clicking katana guard locked into sheath, black-orange cloak billowing forward from momentum. "
        "Row 1 Col 3 (8 sit): Front 3/4 neat formal kneeling seiza sit on ground, katana resting upright cleanly beside own left knee, checking the glowing green jade gourd level in her hands with quiet seriousness. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, crisp LEFT-hand scabbard-tip block/jab thrust forward toward viewer-right, cloak flaring cleanly. "
        "Row 2 Col 2 (10 tap_r): Front 3/4 flashing RIGHT-hand iaijutsu quick-draw horizontal slash forward toward viewer-right with gleaming short blade arc, left hand holding black scabbard at waist! "
        "Row 2 Col 3 (11 crash): Comedic quota-depleted overload — kneeling slumped, holding her jade gourd tilted upside-down completely EMPTY with a tiny puff of white steam, katana stuck half-inch out of sheath, stoic blank blink."
    ),
    "qwen": (
        "Row 1 Col 1 (0 idle): Front 3/4 refined scholar stance, navy gold-rimmed mini top hat on OWN LEFT crown (viewer-right), holding ornate navy-gold 27-rib folding iron fan in OWN RIGHT hand (viewer-left), own left fingers delicately counting fan ribs. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, graceful composed step, RIGHT boot forward, closed iron fan leading gently in right hand, side braid swaying. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite graceful step, LEFT boot forward, right foot trailing, fan tilted downward in counter-rhythm, upper torso turned slightly with stride. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, swift scholarly dash, folding fan snapped cleanly shut tucked along forearm to slice air, side braid streaming behind, navy safety shorts visible beneath swallowtail coat. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, light airborne dash stride with legs cleanly swapped from 3, left hand lightly steadying mini top hat. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT boot planted, LEFT boot lifted, mini top hat strictly on viewer-LEFT crown, navy-gold folding fan visible held in viewer-RIGHT hand.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT boot planted, RIGHT boot lifted, mini top hat STILL strictly on viewer-LEFT crown, folding fan STILL in viewer-RIGHT hand, braid swinging right. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, elegant wind-catcher brake! RIGHT wrist snapping the golden-ginkgo folding fan WIDE OPEN forward as an airbrake, left hand holding onto her mini top hat! "
        "Row 1 Col 3 (8 sit): Front 3/4 dignified seated pose with knees neatly together on ground, folding fan spread across lap as she carefully counts its ribs. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, graceful wide fan-flick strike! Opening the golden-trimmed iron fan wide forward toward viewer-right in a dramatic silhouette. "
        "Row 2 Col 2 (10 tap_r): Front 3/4 crisp closed-fan point thrust! Snapping the iron fan tightly shut and jabbing its golden tip precisely forward toward viewer-right. "
        "Row 2 Col 3 (11 crash): Comedic miscounted-fan overload — sitting squarely on knees on ground (NO floating fragments!), holding a comically jammed crooked half-open fan in both hands, spiral dizzy eyes, one hand holding slipping top hat."
    ),
    "gpt": (
        "Row 1 Col 1 (0 idle): Front 3/4 gentle poised White Dragon Maiden stance, curved white dragon horns, small folded white dragon wings, chest six-petal golden knot emblem, white-sheathed sword at OWN LEFT hip, hands softly clasping in front. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, soft serene step, RIGHT foot forward, wings half-folded politely, white dragon tail curving behind. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite serene step, LEFT foot forward, torso swaying gently, wings shifting slightly with stride. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, graceful low wing-assisted skim! White dragon wings spread wide pressing downward for lift, legs tucked lightly off ground, long silver hair floating. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, smooth aerial glide stride with wings angled cleanly in follow-through and legs swapped clearly from 3. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view gliding/running up-screen, RIGHT foot planted, LEFT foot lifted, symmetrical white dragon wings visible from behind, white dragon tail curving left.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view gliding/running up-screen, LEFT foot planted, RIGHT foot lifted, white dragon wings angled steadily, white dragon tail curving right as rudder. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, protective air-brake! Both white dragon wings flared wide like parachutes to decelerate, both palms raised gently forward projecting a soft translucent golden hexagonal barrier. "
        "Row 1 Col 3 (8 sit): Front 3/4 gentle side-sit directly on ground with white dragon wings folded snugly around shoulders like a blanket and dragon tail curled cleanly beside knees. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, gentle LEFT open palm projecting a crisp glowing golden hexagonal barrier crest forward toward viewer-right. "
        "Row 2 Col 2 (10 tap_r): Front 3/4 earnest RIGHT palm stacking a bright golden hexagonal shield forward toward viewer-right (so over-protective it playfully blocks her own sword hilt!). "
        "Row 2 Col 3 (11 crash): Comedic over-protective self-lock — sitting squarely on ground politely trying to push open a glowing golden hexagonal bubble/barrier that accidentally wrapped around herself, flustered cute expression."
    ),
    "gemini": (
        "Row 1 Col 1 (0 idle): Front 3/4 confident proud star-cat stance, heterochromia (magenta eye viewer-left, gold eye viewer-right), concave 4-pointed star clip on OWN LEFT ear (viewer-right), holding a black carbon-crystal concave 4-pointed star shuriken at fingertips (ZERO sword!). "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, nimble catwalk strut, RIGHT boot forward, shoulder tilted proudly, purple-tipped cat tail held high in S-curve. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite nimble cat-step, LEFT boot forward crossing centerline, black safety shorts crisp beneath carbon dress, tail swishing opposite. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, agile predator cat-pounce dash! Body crouched low, cat ears angled alertly, black 4-pointed star shuriken gripped visibly in trailing hand. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, springy airborne cat-leap with opposite legs cleanly extended/tucked from 3, starry purple hair and tail streaming horizontally. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT boot planted, LEFT boot lifted, purple-black cat ears clear, concave 4-star clip strictly on viewer-LEFT ear, cat tail arcing right.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT boot planted, RIGHT boot lifted, concave 4-star clip STILL strictly on viewer-LEFT ear, cat tail arcing left, clear shoulder counter-turn. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, sharp feline side-skid brake! Knees crouched low bracing diagonally, cat ears pinned alertly (NOT dizzy!), tail hooked forward for counterbalance. "
        "Row 1 Col 3 (8 sit): Front 3/4 smug chic sit with one knee propped up, spinning a black concave 4-pointed star shuriken effortlessly on her fingertip, cat tail curling playfully. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, cocky LEFT-hand finger-snap toward viewer-right summoning tiny glowing purple-gold 4-pointed mini star sparks! "
        "Row 2 Col 2 (10 tap_r): Front 3/4 sharp RIGHT-hand flick throwing her black carbon-crystal concave 4-pointed star shuriken forward toward viewer-right (ZERO curved sword!). "
        "Row 2 Col 3 (11 crash): Comedic swarm-backfire collapse — sitting squarely on ground with cat ears flattened into airplane-ears, two hands shielding head as 3 tiny cute glowing 4-pointed star-chibi sparks crowd comically on top of her head!"
    ),
    "grok": (
        "Row 1 Col 1 (0 idle): Front 3/4 cheeky fencer duel stance, SHARP CRIMSON-RED EYES and tiny fang, cream-blonde corkscrew spiral twin-tails with black bat-wing ruby clips at roots (NO demon horns!), holding dark-crimson basket-hilt rapier lowered casually in OWN RIGHT hand, black-crimson gothic skirt with visible opaque dark shorts/tights. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, playful fencing-step march, RIGHT boot stepping forward with toe pointed, rapier held low at side, spiral twin-tails bouncing. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite step, LEFT boot stepping forward, shoulder angled sharply, twin-tails bouncing out of phase. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, lightning fencer rush! Body pitched forward along the gleaming rapier line aimed ahead, both corkscrew twin-tails streaming cleanly separated behind. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, long airborne fencing lunge-stride with legs clearly swapped from 3, dark safety shorts and crimson trim crisp, sharp cheeky grin. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT red-soled boot planted, LEFT boot lifted, both blonde spiral twin-tails with bat-wing ruby clips separated cleanly so back and rapier in viewer-RIGHT hand are visible.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT red-soled boot planted, RIGHT boot lifted, shoulders counter-rotated, blonde spiral twin-tails staggered high/low, rapier tip still clearly on viewer-RIGHT. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, dramatic fencer en-garde parry brake! Front foot nailed firmly down, back foot pulled back, rapier blade raised diagonally in guard, spiral twin-tails whipping forward. "
        "Row 1 Col 3 (8 sit): Front 3/4 mischievous crooked sit on ground with knees bent aside, resting rapier safely along outer leg, cheekily poking a tiny folded paper kite with one finger. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, teasing LEFT-hand feint flicking a tiny red paper kite/dart forward toward viewer-right while right hand holds rapier low. "
        "Row 2 Col 2 (10 tap_r): Front 3/4 razor-sharp RIGHT-hand fencing straight lunge thrust! Rapier point extending clearly BEYOND her hair silhouette toward viewer-right, fiery crimson eyes locked on target. "
        "Row 2 Col 3 (11 crash): Comedic whiffed-lunge crash — sitting flopped on ground with the little paper kite hilariously stuck flat over half her face, rapier resting harmlessly beside her, still grinning with tiny fang!"
    ),
    "kimi": (
        "Row 1 Col 1 (0 idle): Front 3/4 serene scholarly stance, PAIR OF LONG SLENDER WHITE-JADE RABBIT EARS on head, pale-cyan crescent mark on forehead, long straight silver-grey hair, moon-white & indigo wide-sleeve robe, holding a rolled blank-ivory bamboo-slip scroll clasped with a glowing crescent moon-prism (ZERO text on scroll!). "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, quiet floating-glide step cradling the bamboo-slip scroll in both arms, RIGHT foot forward, long rabbit ears swaying softly. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, CLEARLY opposite forward step, LEFT foot forward (facing STRICTLY RIGHT, never turning left!), scroll ribbon drifting back. "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, brisk scholarly dash while the blank bamboo-slip scroll unrolls behind her like a flowing silvery ribbon tail! Rabbit ears swept gracefully back. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, light stride with opposite legs swapped cleanly from 3, indigo safety shorts visible, scroll ribbon rippling behind. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT foot planted, LEFT sole lifted, long white-jade rabbit ears clearly visible above silver hair, fluffy white rabbit pom-pom tail at lower back, scroll strapped/trailing cleanly.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT foot planted, RIGHT sole lifted, white rabbit ears subtly staggered, white rabbit pom-pom tail clear at waist, scroll ribbon trailing cleanly. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, scroll-anchor stop! The unrolled blank bamboo scroll curls forward in a neat loop halting her momentum as she leans back gently, rabbit ears perked. "
        "Row 1 Col 3 (8 sit): Front 3/4 serene seated pose on ground with knees neatly tucked, blank bamboo-slip scroll spread gently across her lap as she rolls it neatly. "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, LEFT fingers tapping the glowing crescent moon-prism clasp on her scroll forward toward viewer-right, casting a crisp tiny prism glint. "
        "Row 2 Col 2 (10 tap_r): Front 3/4 graceful RIGHT-hand unfurl flick! Whipping a long curving arc of blank bamboo-slip scroll outward toward viewer-right in a crescent sweep. "
        "Row 2 Col 3 (11 crash): Comedic million-context self-tangle — sitting solidly on ground cocooned neatly in loops of her own endless blank bamboo-slip scroll, with BOTH long white-jade rabbit ears popping upright out of the top!"
    ),
    "glm": (
        "Row 1 Col 1 (0 idle): Front 3/4 stoic cool bug-hunter stance, HUGE wide black-white-tipped fennec fox ears, plain dark sleeping eye-mask pushed up on forehead, MASSIVE half-body-height fluffy black fox tail with bold white tip curving clearly out, arms crossed coolly, black-sheathed gold-trimmed curved saber at hip. "
        "Row 1 Col 2 (1 walk_a): Facing RIGHT, crisp stealthy fox-step, RIGHT boot striding clearly forward, left boot clearly back, huge white-tipped fox tail gliding low behind, right hand near saber hilt. "
        "Row 1 Col 3 (2 walk_b): Facing RIGHT, UNMISTAKABLY OPPOSITE stride from 1 — LEFT boot stepping far forward, right boot lifted behind, hips and torso distinctly shifted, fox tail swaying smoothly! (NEVER duplicate 1!). "
        "Row 2 Col 1 (3 run_a): Facing RIGHT, ultra-low streamlined shadow-fox sprint! Torso pitched sharply forward close to ground, right hand gripping curved saber hilt at hip, massive fox tail straight back. "
        "Row 2 Col 2 (4 run_b): Facing RIGHT, swift narrow-track predator stride with legs cleanly swapped from 3, black hair and huge white-tipped tail skimming low. "
        "Row 2 Col 3 (5 back_a): Rear 3/4 view running up-screen, RIGHT boot planted, LEFT boot lifted showing sole, huge fennec ears with dark eye-mask strap across back of head, massive white-tipped fox tail sweeping left, gold-trimmed saber scabbard peeking out.",

        "Row 1 Col 1 (6 back_b): Rear 3/4 view running up-screen, LEFT boot planted, RIGHT boot lifted showing sole, SAME straight spine axis as 5 (no jarring angle flip), massive white-tipped fox tail sweeping right, eye-mask strap clear. "
        "Row 1 Col 2 (7 brake): Facing RIGHT, deadpan cool low-center stop! Hips sunk low in solid stance, massive fluffy white-tipped fox tail whipping around front as counterweight, face completely calm and unbothered (mouth shut!). "
        "Row 1 Col 3 (8 sit): Front 3/4 tidy composed sit on buttocks and folded boots on ground, polishing her black-gold saber scabbard across knees, massive white-tipped fox tail curled cleanly beside boots (NOT under butt). "
        "Row 2 Col 1 (9 tap_l): Front 3/4 turned right, cool LEFT-thumb push on saber guard cracking the golden curved blade open just an inch forward toward viewer-right with sharp glint! "
        "Row 2 Col 2 (10 tap_r): Front 3/4 surgical RIGHT-hand curved-saber short precision slash cleanly across toward viewer-right, black-gold blade silhouette sharp outside body! "
        "Row 2 Col 3 (11 crash): Comedic off-duty nap shutdown — sitting solidly with saber neatly sheathed, dark sleeping eye-mask pulled cleanly DOWN over her eyes, huge fennec ears flopped flat sideways, fluffy white-tipped fox tail wrapped cozy across toes."
    ),
}

PROPS_SHEET_1 = (
    GRID + style +
    "ONLY 6 standalone anime cursor-item icons with bold dark ink outlines, clean silhouette readable even at 24-32 pixels. "
    "NO characters, NO hands, NO text, NO letters, NO numbers, NO shadows. "
    "Row 1 Col 1: Blank pure white vertical office ID badge hanging on a short slim navy-blue lanyard with silver clip. "
    "Row 1 Col 2: Crisp triangular white rice ball (onigiri) wrapped cleanly in a fresh green bamboo leaf. "
    "Row 1 Col 3: Plump warm white pleated Chinese steamed bun (baozi) resting on a tiny crimson bamboo steamer rim. "
    "Row 2 Col 1: Glowing translucent jade-green traditional gourd tied with an orange cord knot. "
    "Row 2 Col 2: Opened deep-navy and gold-trimmed folding iron fan with golden ginkgo leaf pattern. "
    "Row 2 Col 3: Radiant golden hexagonal magic shield emblem with a solid bright core dot."
)

PROPS_SHEET_2 = (
    GRID + style +
    "ONLY 6 standalone anime cursor-item icons with bold dark ink outlines, clean silhouette readable even at 24-32 pixels. "
    "NO characters, NO hands, NO text, NO letters, NO numbers, NO shadows. "
    "Row 1 Col 1: Sleek black carbon-crystal CONCAVE FOUR-POINTED STAR shuriken with glowing purple-magenta core (strictly 4 points, NOT 5!). "
    "Row 1 Col 2: Ornate dark-crimson and gold European rapier basket-hilt with short gleaming diagonal blade tip. "
    "Row 1 Col 3: Silver-indigo crescent moon cradling a shimmering diamond prism scroll clasp. "
    "Row 2 Col 1: Black-sheathed curved katana/saber with golden wave trim in a bold thick crescent silhouette. "
    "Row 2 Col 2: Bright lime-yellow classic tennis ball with crisp white curved seam. "
    "Row 2 Col 3: Cute blank iced coffee cup with straw."
)


def gen_char(job):
    cid, idx = job
    key = "AB"[idx]
    out = RAW_V2 / f"{cid}_{key}.png"
    images = refs(cid)[:1]
    if cid == "workercat":
        # Feed front clean + action reference cards for workercat!
        images = refs(cid)[:2] if idx == 0 else [refs(cid)[0], refs(cid)[2], refs(cid)[3]]
    elif cid == "doubao" and idx == 1:
        # Feed front clean + steamed bun ref for sit pose
        images = refs(cid)[:2]
    prompt = (
        GRID + style
        + " Keep the exact same character identity, outfit, colors, and 2.8-head chibi proportions matching the first reference image. "
        + LOCKS[cid] + " " + POSES[cid][idx]
    )
    generate(out, prompt, images, ratio="3:2")


def gen_props():
    generate(RAW_V2 / "props_v2_1.png", PROPS_SHEET_1, [], ratio="3:2")
    generate(RAW_V2 / "props_v2_2.png", PROPS_SHEET_2, [], ratio="3:2")


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "all"
    if mode == "props":
        gen_props()
    elif mode in IDS:
        gen_char((mode, 0))
        gen_char((mode, 1))
    else:
        jobs = [(cid, k) for cid in IDS for k in (0, 1)]
        with ThreadPoolExecutor(max_workers=1) as ex:
            list(ex.map(gen_char, jobs))
            gen_props()
        print("ALL_V2_SHEETS_AND_PROPS_DONE", flush=True)
