extensions [ table ]

;; =====================
;; COMBINED CODE (512 x 512, patch-size 2)
;; =====================

globals [
  battlefield-width
  battlefield-height

  ;; Terrain counters (from first file)
  water-patches
  canal-bank-patches
  sandy-patches
  desert-patches
  road-patches
  chinese-farm-patches
  bridgehead-patches

  bridgehead-attack
  bridgehead-defend
  q-tables-israeli
  q-tables-egyptian
  i-alpha
  i-gamma
  i-epsilon
  e-alpha
  e-gamma
  e-epsilon
  group-counter
  chinese-farm-center
  strategic-locations
  bridgehead-zone
  bridgehead-controlled-by
  israeli-reinforcements-spawned?
  egyptian-reinforcements-spawned?
  reinforcement-tick
  israeli-farm-count   ;; farm patches held by each side, counted once per tick
  egyptian-farm-count
  battle-over?
  egypt-attacking?     ;; true while Egypt is ordered to attack the bridgehead (see egypt-plan)

  ;; Two-layer learning (see TWO-LAYER LEARNING near the end of the code)
  egypt-order          ;; 0 hold, 1 counterattack, 2 attack the bridgehead, 3 block the roads, 4 no commander
  commander-q          ;; 54 situations x 3 orders
  group-q              ;; 24 situations x 4 actions
  commander-state commander-ground
  road-open-ticks      ;; ticks so far in which Israel had a supplied bridgehead
  commander-road-ticks
  commander-tanks-lost
  egypt-tanks-ever     ;; Egypt's tanks at the start of the battle, plus any reinforcements
  israel-commander-q   ;; Israel's own tables, same shape as Egypt's
  israel-group-q
  israel-state
  israel-order
  israel-road-ticks
  egypt-orders-given   ;; this battle's [situation order supplied-ticks farm-ground tanks-lost], for learning from whole battles
  israel-orders-given
  squad-side
  squad-road-share     ;; share of the last 5 ticks in which Israel was supplied
  squad-road-ticks
  israeli-farm-ground  ;; looked up once per tick, because ground changes hands after all units move
  tirtur-line          ;; the patches on each road
  akavish-line
  open-to-israel
  open-to-egypt
  israeli-mine-losses  ;; Israeli tanks lost to mines so far
  squad-count          ;; the lists below hold one entry per squad
  squad-action squad-state squad-x squad-y squad-ground squad-size squad-kills
]

breed [israeli-tanks israeli-tank]
breed [egyptian-tanks egyptian-tank]
breed [infantry soldier]

patches-own [
  final-color
  terrain-type
  captured-by
  is-strategic
  strategic-value
  defensive-bonus
  control-time
  fortified?
  mine?
  bridgehead?
  tirtur-distance     ;; patches to each road from the junction to the canal crossing
  akavish-distance
]

turtles-own [
  state
  action
  team
  group-id
  defense-center  ;; Used for Egyptian defensive positioning
  last-state      ;; For death penalty updates
  last-action     ;; For death penalty updates
  squad           ;; Egyptian group of about 25 that decides together
  post            ;; where an Egyptian unit started, for the hold order
  post-ground     ;; farm patches within 15 of its post
  dug-in?         ;; started in the farm's irrigation ditches
]

;------------------------------------------------
; SETUP
;------------------------------------------------
to setup
  ;; Keep what Egypt has learned from earlier battles
  let kept-commander-q commander-q
  let kept-group-q group-q
  let kept-israel-commander-q israel-commander-q
  let kept-israel-group-q israel-group-q
  clear-all
  set commander-q kept-commander-q
  set group-q kept-group-q
  set israel-commander-q kept-israel-commander-q
  set israel-group-q kept-israel-group-q
  if not is-list? commander-q or not is-list? group-q or not is-list? israel-commander-q [ forget-learning ]

  ;; --------------------------------------------
  ;; 1) WORLD SIZE: 512 x 512
  ;; 2) PATCH SIZE: 2
  ;; --------------------------------------------
  set battlefield-width 512
  set battlefield-height 512
  resize-world 0 (battlefield-width - 1) 0 (battlefield-height - 1)
  set-patch-size 2

  ;; Initialize Q-learning parameters
  set bridgehead-attack 35
  set bridgehead-defend 25
  set i-alpha 0.7
  set i-gamma 0.5
  set i-epsilon 0.7
  set e-alpha 0.8
  set e-gamma 0.4
  set e-epsilon 0.5
  set q-tables-israeli []
  set q-tables-egyptian []
  set group-counter 0
  set battle-over? false
  set egypt-orders-given []
  set israel-orders-given []
  set egypt-attacking? false
  set strategic-locations []

  ;; -------------------------------------------------------
  ;; TERRAIN SETUP
  ;;  - Initialize all patches as sandy/desert-west FIRST
  ;; -------------------------------------------------------
  set water-patches 0
  set canal-bank-patches 0
  set sandy-patches 0
  set desert-patches 0
  set road-patches 0
  set chinese-farm-patches 0
  set bridgehead-patches 0
  set israeli-reinforcements-spawned? false
  set egyptian-reinforcements-spawned? false
  set reinforcement-tick 50  ; When reinforcements arrive


  ;; Step A: Initialize everything to sandy color + desert-west
  ask patches [
    set final-color [230 239 184]  ;; sandy color
    set terrain-type "desert-west"
    set captured-by ""
    set is-strategic false
    set fortified? false
    set mine? false
    set bridgehead? false
    set defensive-bonus 0
    set control-time 0
    set strategic-value 0
  ]

  ;; Step B: Process each mask in turn
  set water-patches          process-mask "./Images/terrain_masks/water_mask.png"          [212 240 254]
  set canal-bank-patches     process-mask "./Images/terrain_masks/canal-bank_mask.png"     [208 229 172]
  set sandy-patches          process-mask "./Images/terrain_masks/sandy_mask.png"          [230 239 184]
  set desert-patches         process-mask "./Images/terrain_masks/desert_mask.png"         [255 229 202]
  set road-patches           process-mask "./Images/terrain_masks/road_mask.png"           [ 66  66  66]
  set chinese-farm-patches   process-mask "./Images/terrain_masks/chinese-farm_mask.png"   [  0 255   0]

  ;; Step C: Assign final pcolor to each patch & set terrain-type if changed
  ask patches [
    set pcolor final-color

    if final-color = [212 240 254] [
      set terrain-type "water"
    ]
    if final-color = [208 229 172] [  ;; canal-bank
      set terrain-type "desert-west"
    ]
    if final-color = [230 239 184] [  ;; sandy
      set terrain-type "desert-west"
    ]
    if final-color = [255 229 202] [  ;; desert
      set terrain-type "desert-west"
    ]
    if final-color = [ 66  66  66] [
      set terrain-type "road"
    ]
    if final-color = [  0 255   0] [
      set terrain-type "chinese-farm"
      set captured-by "none"
    ]
  ]


  ;; Identify the set of Chinese Farm patches
  set chinese-farm-patches patches with [ terrain-type = "chinese-farm" ]

  ;; Arbitrary reference center for Chinese Farm (same concept):
  set chinese-farm-center patch 40 50

  ;; ------------------------------------------------------------
  ;; 3) NEW STRATEGIC LOCATIONS (SCALED)
  ;;    Old: (405,916), (416,715), (530,442)
  ;;    New: (202,458), (208,358), (265,221)
  ;; ------------------------------------------------------------
  setup-strategic-locations
  setup-patch-properties  ;; gives strategic locations their defence bonus

  ;; Define the bridgehead zone (unchanged)
  setup-bridgehead-zone

  ;; Setup Egyptian forces at the scaled strategic coords
  setup-egyptian-troops-on-strategic

  ;; Setup rest of the second file’s logic
  setup-units
  setup-fortified-lines
  setup-mines
  if starting-forces = "historical" [ setup-historical-forces ]
  setup-roads
  setup-squads
  set egypt-tanks-ever count egyptian-tanks

  reset-ticks

  ;; Show final counts (optional)
  show (word "Number of water patches assigned: " water-patches)
  show (word "Number of canal-bank patches assigned: " canal-bank-patches)
  show (word "Number of sandy patches assigned: " sandy-patches)
  show (word "Number of desert patches assigned: " desert-patches)
  show (word "Number of road patches assigned: " road-patches)
  show (word "Number of Chinese farm patches assigned: " chinese-farm-patches)
  show (word "Number of bridgehad patches assigned: " bridgehead-patches)
end


;; The egypt-plan chooser sets who decides Egypt's overall strategy:
;; - "hold": never attacks the bridgehead, only retakes ground lost within 15 patches
;; - "attack at tick 35": attacks after a fixed time, whatever Israel does
;; - "attack when threatened": attacks while Israel holds 25 or more bridgehead patches
;; - "block the roads": every group goes to one of the two roads and stays on it
;; - "commander": a learning commander gives a new order every commander-turn ticks
;; - "random commander": gives a random order every commander-turn ticks, for comparison
;; - "no commander": no orders, so groups are on their own
to update-egypt-plan
  if egypt-plan = "hold" [ set egypt-order 0 ]
  if egypt-plan = "attack at tick 35" [
    set egypt-order ifelse-value (ticks >= bridgehead-attack) [ 2 ] [ 1 ]
  ]
  if egypt-plan = "attack when threatened" [
    set egypt-order ifelse-value ((count bridgehead-zone with [captured-by = "israeli"]) >= 25) [ 2 ] [ 1 ]
  ]
  if egypt-plan = "block the roads" [ set egypt-order 3 ]
  if egypt-plan = "no commander" [ set egypt-order 4 ]
  if (egypt-plan = "commander" or egypt-plan = "random commander") and ticks mod commander-turn = 0 [ commander-decides ]
  set egypt-attacking? (egypt-order = 2)
end

to spawn-reinforcements
  ;; Israel's brigade was only built back up on the evening of 16 October, after the 200 ticks end
  if starting-forces = "historical" [ stop ]
  if ticks = reinforcement-tick [
    ;; Israeli reinforcements
    create-israeli-tanks 40 [  ; 20 new tanks
      set group-id group-counter
      set team "israeli"
      set shape "circle"
      set color 135
      setxy (300 - 15 + random 31) (300 - 15 + random 31)  ; Spawn near original Israeli positions
      set state (list xcor ycor)
      set action ""
    ]
    set group-counter group-counter + 1

    create-infantry 30 [  ; 30 new infantry
      set group-id group-counter
      set team "israeli"
      set shape "person"
      set color 0
      setxy (300 - 15 + random 31) (300 - 15 + random 31)
      set state (list xcor ycor)
      set action ""
    ]
    set group-counter group-counter + 1

    ;; Egyptian reinforcements
    create-egyptian-tanks 40 [  ; 15 new tanks
      set group-id group-counter
      set team "egyptian"
      set squad -1
      set shape "triangle"
      set color 25
      setxy (200 - 10 + random 30) (360 - 10 + random 30)  ; Spawn near original Egyptian positions
      set state (list xcor ycor)
      set action "hold-position"
    ]
    set egypt-tanks-ever egypt-tanks-ever + 40
    set group-counter group-counter + 1

    create-infantry 50 [  ; 25 new infantry
      set group-id group-counter
      set team "egyptian"
      set squad -1
      set shape "person"
      set color 15
      setxy (200 - 10 + random 30) (360 - 10 + random 30)
      set state (list xcor ycor)
      set action "hold-position"
    ]
    set group-counter group-counter + 1

    setup-squads
    show "Reinforcements have arrived for both sides!"
    set israeli-reinforcements-spawned? true
    set egyptian-reinforcements-spawned? true
  ]
end


;------------------------------------------------
; process-mask (unchanged from before)
;------------------------------------------------
to-report process-mask [mask-file rgb-list]
  import-pcolors mask-file
  let assigned 0
  ask patches [
    if pcolor = white [
      set final-color rgb-list
      set assigned assigned + 1
    ]
  ]
  report assigned
end

;------------------------------------------------
; Setup the Bridgehead Zone (unchanged)
;------------------------------------------------
to setup-bridgehead-zone
   set bridgehead-zone patches with [
     ; Custom polygon check with terrain type filter
     terrain-type = "chinese-farm" and
     in-polygon?
     (list
       (list 180 288)  ; First point
       (list 290 340)  ; Second point
       (list 280 315)  ; Third point
       (list 200 252)  ; Fourth point
     )
   ]
   ask bridgehead-zone [
     set bridgehead-patches 1 + bridgehead-patches
     set pcolor magenta
     set bridgehead? true
     set strategic-value 15
   ]
end

to-report in-polygon? [polygon]
  let x pxcor
  let y pycor
  let inside? false
  let j (length polygon) - 1

  foreach range (length polygon) [ i ->
    let l item i polygon
    let pj item j polygon

    let xi item 0 l
    let yi item 1 l
    let xj item 0 pj
    let yj item 1 pj

    let intersect
      ((yi > y) != (yj > y)) and
      (x < (xj - xi) * (y - yi) / (yj - yi) + xi)

    if intersect [ set inside? (not inside?) ]
    set j i
  ]

  report inside?
end

;------------------------------------------------
; Setup the three strategic locations at half coords
;   (202,458), (208,358), (265,221)
;------------------------------------------------
to setup-strategic-locations
  create-strategic-location 210 370
  create-strategic-location 200 380
  create-strategic-location 200 360
end

to create-strategic-location [x y]
  let location-patches patches with [
    pxcor >= (x - 5) and pxcor <= (x + 5) and
    pycor >= (y - 5) and pycor <= (y + 5) and
    terrain-type = "chinese-farm"
  ]
  ask location-patches [
    set is-strategic true
    set pcolor violet
    set strategic-value 5
  ]
  set strategic-locations (patch-set strategic-locations location-patches)
end

;;------------------------------------------------
;; Setup Egyptian Troops on the new strategic coords
;;   (202, 458), (208, 358), (265, 221)
;;------------------------------------------------
;to setup-egyptian-troops-on-strategic
;
;  ;; Strategic Location 1: (202,458)
;  create-egyptian-tanks 60 [
;    set group-id group-counter
;    set team "egyptian"
;    set shape "triangle"
;    set color 25
;    setxy 202 458
;    set state (list xcor ycor)
;    set action "hold-position"
;    set size 1.5
;  ]
;  set group-counter group-counter + 1
;
;  create-infantry 50 [
;    set group-id group-counter
;    set team "egyptian"
;    set shape "person"
;    set color 15
;    setxy 202 458
;    set state (list xcor ycor)
;    set action "hold-position"
;    set size 1.5
;  ]
;  set group-counter group-counter + 1
;
;  ;; Strategic Location 2: (208,358)
;  create-egyptian-tanks 50 [
;    set group-id group-counter
;    set team "egyptian"
;    set shape "triangle"
;    set color 25
;    setxy 208 358
;    set state (list xcor ycor)
;    set action "hold-position"
;    set size 1.5
;  ]
;  set group-counter group-counter + 1
;
;  create-infantry 40 [
;    set group-id group-counter
;    set team "egyptian"
;    set shape "person"
;    set color 15
;    setxy 208 358
;    set state (list xcor ycor)
;    set action "hold-position"
;    set size 1.5
;  ]
;  set group-counter group-counter + 1
;
;  ;; Strategic Location 3: (265,221)
;  create-egyptian-tanks 40 [
;    set group-id group-counter
;    set team "egyptian"
;    set shape "triangle"
;    set color 25
;    setxy 265 221
;    set state (list xcor ycor)
;    set action "hold-position"
;    set size 1.5
;  ]
;  set group-counter group-counter + 1
;
;  create-infantry 35 [
;    set group-id group-counter
;    set team "egyptian"
;    set shape "person"
;    set color 15
;    setxy 265 221
;    set state (list xcor ycor)
;    set action "hold-position"
;    set size 1.5
;  ]
;  set group-counter group-counter + 1
;end

to setup-egyptian-troops-on-strategic
  ;; e.g., one big batch of 60 tanks around (200,350)
  create-egyptian-tanks 75 [
    set group-id group-counter
    set team "egyptian"
    set shape "triangle"
    set color 25
    ;; random within ±20 of (200,350)
    let rx (200 - 10 + random 30)
    let ry (360 - 10 + random 30)
    setxy rx ry
    set state (list xcor ycor)
    set action "hold-position"
    set size 1.5
  ]
  set group-counter group-counter + 1

   create-egyptian-tanks 50 [
    set group-id group-counter
    set team "egyptian"
    set shape "triangle"
    set color 25
    ;; random within ±20 of (200,350)
    let rx (190 - 10 + random 30)
    let ry (360 - 10 + random 30)
    setxy rx ry
    set state (list xcor ycor)
    set action "hold-position"
    set size 1.5
  ]
  set group-counter group-counter + 1

   create-egyptian-tanks 50 [
    set group-id group-counter
    set team "egyptian"
    set shape "triangle"
    set color 25
    ;; random within ±20 of (200,350)
    let rx (190 - 10 + random 30)
    let ry (360 - 10 + random 30)
    setxy rx ry
    set state (list xcor ycor)
    set action "hold-position"
    set size 1.5
  ]
  set group-counter group-counter + 1


  ;; e.g., another batch of 50 infantry around the same region
  create-infantry 150 [
    set group-id group-counter
    set team "egyptian"
    set shape "person"
    set color 15
    let rx (200 - 10 + random 30)
    let ry (370 - 10 + random 30)
    setxy rx ry
    set state (list xcor ycor)
    set action "hold-position"
    set size 1.5
  ]
  set group-counter group-counter + 1

  create-infantry 150 [
    set group-id group-counter
    set team "egyptian"
    set shape "person"
    set color 15
    let rx (225 - 10 + random 20)
    let ry (380 - 10 + random 20)
    setxy rx ry
    set state (list xcor ycor)
    set action "hold-position"
    set size 1.5
  ]
  set group-counter group-counter + 1
end

;------------------------------------------------
; Setup Israeli Units, Fortifications, Mines, etc.
; (unchanged from the second file)
;------------------------------------------------
;; The night of 15 to 16 October 1973: 200 ticks is about 24 hours, from 4 pm.
;; - Israel: Reshef's brigade, 97 tanks, in the class model's two starting areas.
;; - Egypt: 136 tanks. The 14th Armoured Brigade (39 tanks) and half the infantry hold
;;   the Tirtur-Lexicon crossroads by the farm. The rest (97 tanks) is further north.
;; Infantry numbers are the class model's, because one soldier here is not one man.
to setup-historical-forces
  ask turtles [ die ]
  set group-counter 0
  historical-group "israeli" "tank" 57 300 300 15
  historical-group "israeli" "tank" 40 250 250 15
  historical-group "israeli" "infantry" 250 300 300 15
  historical-group "israeli" "infantry" 100 250 250 15
  historical-group "egyptian" "tank" 39 215 292 15
  historical-group "egyptian" "infantry" 150 215 292 15
  ask turtles with [ team = "egyptian" ] [ set dug-in? true ]
  historical-group "egyptian" "tank" 66 205 365 15
  historical-group "egyptian" "tank" 31 195 365 15
  historical-group "egyptian" "infantry" 150 215 375 15
end

to historical-group [side kind n x y spread]
  ;; Israeli units form groups of 5, as in setup-units
  let step-size ifelse-value (side = "israeli") [ 5 ] [ n ]
  let made 0
  while [ made < n ] [
    let cluster-x x - spread + random (2 * spread + 1)
    let cluster-y y - spread + random (2 * spread + 1)
    create-turtles min (list step-size (n - made)) [
      set breed ifelse-value (kind = "infantry") [ infantry ] [ ifelse-value (side = "israeli") [ israeli-tanks ] [ egyptian-tanks ] ]
      set group-id group-counter
      set team side
      set shape ifelse-value (kind = "infantry") [ "person" ] [ ifelse-value (side = "israeli") [ "circle" ] [ "triangle" ] ]
      set color ifelse-value (side = "israeli") [ ifelse-value (kind = "infantry") [ 0 ] [ 135 ] ] [ ifelse-value (kind = "infantry") [ 15 ] [ 25 ] ]
      ifelse side = "israeli" [ setxy cluster-x cluster-y ] [
        ;; Egyptians don't start on their own mines
        move-to one-of patches with [ abs (pxcor - x) <= spread and abs (pycor - y) <= spread and not mine? ]
      ]
      set state (list xcor ycor)
      set action ifelse-value (side = "israeli") [ "" ] [ "hold-position" ]
      if side = "egyptian" [ set size 1.5 ]
    ]
    set made made + step-size
    set group-counter group-counter + 1
  ]
end

to setup-units
  ;; Israeli Tanks: 5 groups of 5
  repeat 15 [
;    let cluster-x (25 + random 15)
;    let cluster-y (5 + random 5)
     let cluster-x (300 - 15 + random 31)  ; random integer in [285..315]
     let cluster-y (300 - 15 + random 31)
    create-israeli-tanks 5 [
      set group-id group-counter
      set team "israeli"
      set shape "circle"
      set color 135
      setxy cluster-x cluster-y
      set state (list xcor ycor)
      set action ""
    ]
    set group-counter group-counter + 1
  ]

  repeat 10 [
;    let cluster-x (25 + random 15)
;    let cluster-y (5 + random 5)
     let cluster-x (250 - 15 + random 31)  ; random integer in [285..315]
     let cluster-y (250 - 15 + random 31)
    create-israeli-tanks 5 [
      set group-id group-counter
      set team "israeli"
      set shape "circle"
      set color 135
      setxy cluster-x cluster-y
      set state (list xcor ycor)
      set action ""
    ]
    set group-counter group-counter + 1
  ]

  repeat 20 [
;    let cluster-x (25 + random 15)
;    let cluster-y (5 + random 5)
     let cluster-x (250 - 15 + random 31)
     let cluster-y (250 - 15 + random 31)
    create-infantry 5 [
      set group-id group-counter
      set team "israeli"
      set shape "person"
      set color 0
      setxy cluster-x cluster-y
      set state (list xcor ycor)
      set action ""
    ]
    set group-counter group-counter + 1
  ]

  ;; Israeli Infantry: 5 groups of 5
  repeat 50 [
;    let cluster-x (25 + random 15)
;    let cluster-y (5 + random 5)
     let cluster-x (300 - 15 + random 31)
     let cluster-y (300 - 15 + random 31)
    create-infantry 5 [
      set group-id group-counter
      set team "israeli"
      set shape "person"
      set color 0
      setxy cluster-x cluster-y
      set state (list xcor ycor)
      set action ""
    ]
    set group-counter group-counter + 1
  ]
end

to go
  if battle-over? and stop-when-beaten? [ stop ]

  ;; Count once per tick instead of once per unit (used in compute-reward)
  set israeli-farm-count count chinese-farm-patches with [captured-by = "israeli"]
  set egyptian-farm-count count chinese-farm-patches with [captured-by = "egyptian"]
  set israeli-farm-ground chinese-farm-patches with [ captured-by = "israeli" ]
  set open-to-israel bridgehead-zone with [ captured-by != "israeli" ]
  set open-to-egypt bridgehead-zone with [ captured-by != "egyptian" ]
  update-egypt-plan
  if israel-mode != "class rules" and ticks mod commander-turn = 0 [ israel-commander-decides ]
  if group-mode != "scripts" or israel-mode != "class rules" [ squads-decide ]

  ;; All units act in one random order, so neither side always shoots first
  ask turtles [
    ifelse breed = infantry [
      ifelse team = "israeli" [ ifelse israel-mode = "class rules" [ q-learn-move-israeli-infantry ] [ israeli-squad-member-act 3 3 ] ]
        [ ifelse group-mode = "scripts" [ q-learn-move-egyptian-infantry ] [ squad-member-act 3 3 ] ]
    ] [
      ifelse team = "israeli" [ ifelse israel-mode = "class rules" [ q-learn-move-israeli ] [ israeli-squad-member-act 4 2 ] ]
        [ ifelse group-mode = "scripts" [ q-learn-move-egyptian ] [ squad-member-act 4 2 ] ]
    ]
  ]
  capture-chinese-farm
  reinforce-chinese-farm
  if not battle-over? [ check-win-condition ]
  check-landmines
  if israel-supplied? [ set road-open-ticks road-open-ticks + 1 ]
  spawn-reinforcements
  ;;show (word "Israeli Units: " count turtles with [team = "israeli"])
  ;;show (word "Egyptian Units: " count turtles with [team = "egyptian"])
  tick
end

;------------------------------------------------
; Q-LEARNING FOR ISRAELI UNITS
;------------------------------------------------
to q-learn-move-israeli
  ; Record the current state and chosen action for later use (e.g., in death penalty)
  let s (list xcor ycor)
  set last-state s
  let a choose-action-israeli s
  set last-action a

  let oldx xcor
  let oldy ycor

  ; Check if unit is stuck (minimal movement) and force a random move
  if (distancexy oldx oldy) < 0.1 and random-float 1 < 0.3 [
    set heading random 360
    fd 1
  ]

  ;; Check for nearby strategic locations
  let nearby-strategic-patches strategic-locations with [distance myself <= 200]
  ifelse any? nearby-strategic-patches and random-float 1 < 0.7 [
    ;; If strategic locations are nearby, move toward the closest one
    let target min-one-of nearby-strategic-patches [distance myself]
    if target != nobody [
      face target
      fd 1.5  ;; Move faster toward strategic locations
    ]
  ][
    ;; Otherwise, follow original movement logic:
    ifelse [terrain-type] of patch-here != "chinese-farm" [
      move-toward-chinese-farm
    ]
    [
      ; If within the Chinese Farm, check for nearby enemy units
      ifelse any? turtles with [team = "egyptian"] in-radius 3 [
        let target min-one-of turtles with [team = "egyptian"] [distance myself]
        if target != nobody [
          face target
          fd 1
        ]
      ]
      [
        ; If no enemy nearby, execute the chosen action
        execute-action a

        ; Try to move toward nearby uncaptured territory if needed
        if [captured-by] of patch-here = "israeli" [
          let uncaptured-nearby patches in-radius 5 with [terrain-type = "chinese-farm" and captured-by != "israeli"]
          if any? uncaptured-nearby [
            face min-one-of uncaptured-nearby [distance myself]
            fd 1
          ]
        ]
      ]
    ]
  ]

  ; Keep unit close to its group (do not stray too far)
  if distance my-group-center > 5 [ setxy oldx oldy ]

  ; Attack nearby Egyptian enemy units and apply death penalty if they are hit
  ask egyptian-tanks in-radius 2 [
    if random-float 1 < hit-chance myself [ penalize-death ]
  ]
  ask infantry with [team = "egyptian"] in-radius 2 [
    if random-float 1 < hit-chance myself [ penalize-death ]
  ]

  let s2 (list xcor ycor)
  let r compute-reward s s2

  ; Add bonus reward for capturing territory with a special bonus for strategic locations
  if [terrain-type] of patch-here = "chinese-farm" and [captured-by] of patch-here != "israeli" [
    ifelse [is-strategic] of patch-here [
      set r r + 2000  ;; Higher bonus for strategic locations
      ;;show (word "Israeli unit " who " captured a strategic location!")
    ][
      set r r + 1000  ;; Regular bonus for standard patches
    ]
  ]

  update-q-table-israeli s a r s2
end

;------------------------------------------------
; Q-LEARNING FOR EGYPTIAN TANKS
;------------------------------------------------
to q-learn-move-egyptian
  ; Record current state and chosen action
  let s (list xcor ycor)
  set last-state s
  let a choose-action-egyptian s
  set last-action a

  let oldx xcor
  let oldy ycor

  ; If in "hold-position" mode, adjust movement accordingly
  if action = "hold-position" [
    if [terrain-type] of patch-here != "chinese-farm" [
      move-toward-chinese-farm
      stop
    ]
    if (not is-list? defense-center) or (defense-center = 0) [
      set defense-center (list xcor ycor)
    ]
    let strategic-israeli-captured strategic-locations with [(captured-by = "israeli") and distance myself <= 200]
    ifelse any? strategic-israeli-captured [
      ;;show (word "Egyptian tank " who " detected captured strategic location!")
      set action "surround"
    ][
      ifelse any? turtles with [team = "israeli"] in-radius 10 [
        ;;show (word "Egyptian tank " who " detected an Israeli unit!")
        set action "surround"
      ][
        let israeli-captured-nearby patches in-radius 12 with [terrain-type = "chinese-farm" and captured-by = "israeli"]
        ifelse any? israeli-captured-nearby [
          ;;show (word "Egyptian tank " who " moving to recapture territory!")
          face min-one-of israeli-captured-nearby [distance myself]
          fd 1.5
          if random-float 1 < 0.3 [
            set action "surround"
          ]
        ][
          ifelse random-float 1 < 0.7 [
            rt (random 40 - 20)
            fd 0.75
            if distancexy (item 0 defense-center) (item 1 defense-center) > 7 [
              face patch (item 0 defense-center) (item 1 defense-center)
              fd 1
            ]
          ][
            rt (random 90 - 45)
            fd 1.5
          ]
        ]
        stop
      ]
    ]
  ]

  ; Regular movement for Egyptian tanks
  let strategic-targets strategic-locations with [(captured-by = "israeli" or captured-by = "none") and distance myself <= 200]
  ifelse any? strategic-targets and random-float 1 < 0.8 [
    let target min-one-of strategic-targets [distance myself]
    if target != nobody [
      face target
      fd 2
      ;;show (word "Egyptian tank " who " moving toward strategic location!")
    ]
  ][
    let nearby-israeli-tanks israeli-tanks in-radius 50
    let nearby-israeli-infantry infantry with [team = "israeli"] in-radius 15
    ifelse any? nearby-israeli-tanks or any? nearby-israeli-infantry [
      let nearest-enemy min-one-of (turtle-set nearby-israeli-tanks nearby-israeli-infantry) [ distance myself ]
      if nearest-enemy != nobody [
        set a "surround"
        face nearest-enemy
        fd 1.25
      ]
    ]
    [
      let israeli-captured patches in-radius 15 with [terrain-type = "chinese-farm" and captured-by = "israeli"]
      ifelse any? israeli-captured [
        face min-one-of israeli-captured [distance myself]
        fd 2
        if [terrain-type] of patch-here = "chinese-farm" [
          ask patch-here [
            set captured-by "egyptian"
            set pcolor green
          ]
        ]
      ]
      [
        ifelse [terrain-type] of patch-here != "chinese-farm" [
          move-toward-chinese-farm
        ]
        [
          ifelse random-float 1 < 0.6 [
            execute-action "defend"
          ]
          [
            execute-action a
            if random-float 1 < 0.15 [
              rt (random 180 - 90)
              fd 1.5
            ]
          ]
          if distance my-group-center > 8 [
            face my-group-center
            fd 1
          ]
        ]
      ]
    ]
  ]

  if action = "hold-position" and random-float 1 < 0.85 [
    set action "hold-position"
  ]

  let kills 0
  ask israeli-tanks in-radius 2 [
    if random-float 1 < hit-chance myself [
      penalize-death
      set kills kills + 1
    ]
  ]
  ask infantry with [team = "israeli"] in-radius 2 [
    if random-float 1 < hit-chance myself [
      penalize-death
      set kills kills + 1
    ]
  ]

  let s2 (list xcor ycor)
  let r compute-reward s s2

  set r (r + 50 * kills)
  if [terrain-type] of patch-here = "chinese-farm" and [captured-by] of patch-here = "israeli" [
    ifelse [is-strategic] of patch-here [
      set r r + 2000
      ;;show (word "Egyptian tank " who " recaptured a strategic location!")
    ][
      set r r + 1000
    ]
  ]

  update-q-table-egyptian s a r s2
end

;------------------------------------------------
; Q-LEARNING FOR ISRAELI INFANTRY
;------------------------------------------------
to q-learn-move-israeli-infantry
  ; Record current state and chosen action
  let s (list xcor ycor)
  set last-state s
  let a choose-action-israeli s
  set last-action a

  let oldx xcor
  let oldy ycor

  ;; Check for nearby strategic locations
  let nearby-strategic-patches strategic-locations with [distance myself <= 200]
  ifelse any? nearby-strategic-patches and random-float 1 < 0.7 [
    let target min-one-of nearby-strategic-patches [distance myself]
    if target != nobody [
      face target
      fd 1.5
    ]
  ][
    ifelse [terrain-type] of patch-here != "chinese-farm" [
      move-toward-chinese-farm
    ]
    [
      execute-action a
      if distance my-group-center > 5 [ setxy oldx oldy ]
    ]
  ]

  ; Attack nearby Egyptian infantry with death penalty applied
  ;; Range 3 matches Egyptian infantry (was 10)
  ask infantry with [team = "egyptian"] in-radius 3 [
    if random-float 1 < hit-chance myself [ penalize-death ]
  ]

  let s2 (list xcor ycor)
  let r compute-reward s s2

  ; Bonus reward for capturing territory
  if [terrain-type] of patch-here = "chinese-farm" and [captured-by] of patch-here != "israeli" [
    ifelse [is-strategic] of patch-here [
      set r r + 1500
      ;;show (word "Israeli infantry " who " captured a strategic location!")
    ][
      set r r + 750
    ]
  ]

  update-q-table-israeli s a r s2
end

;------------------------------------------------
; Q-LEARNING FOR EGYPTIAN INFANTRY
;------------------------------------------------
to q-learn-move-egyptian-infantry
  ; Record current state and chosen action
  let s (list xcor ycor)
  set last-state s
  let a choose-action-egyptian s
  set last-action a

  let oldx xcor
  let oldy ycor

  if action = "hold-position" [
    if [terrain-type] of patch-here != "chinese-farm" [
      move-toward-chinese-farm
      stop
    ]
    if (not is-list? defense-center) or (defense-center = 0) [
      set defense-center (list xcor ycor)
    ]
    let strategic-israeli-captured strategic-locations with [(captured-by = "israeli") and distance myself <= 200]
    ifelse any? strategic-israeli-captured [
      ;;show (word "Egyptian infantry " who " detected captured strategic location!")
      set action "surround"
    ][
      ifelse any? turtles with [team = "israeli"] in-radius 20 [
        ;show (word "Egyptian infantry " who " detected an Israeli unit!")
        set action "surround"
      ][
        let israeli-captured-nearby patches in-radius 10 with [terrain-type = "chinese-farm" and captured-by = "israeli"]
        ifelse any? israeli-captured-nearby [
          ;;show (word "Egyptian infantry " who " moving to recapture territory!")
          face min-one-of israeli-captured-nearby [distance myself]
          fd 1.25
          if random-float 1 < 0.3 [
            set action "surround"
          ]
        ][
          rt (random 40 - 20)
          fd 0.75
          if distancexy (item 0 defense-center) (item 1 defense-center) > 7 [
            face patch (item 0 defense-center) (item 1 defense-center)
            fd 1
          ]
        ]
        stop
      ]
    ]
  ]

  let strategic-targets strategic-locations with [(captured-by = "israeli" or captured-by = "none") and distance myself <= 200]
  ifelse any? strategic-targets and random-float 1 < 0.8 [
    let target min-one-of strategic-targets [distance myself]
    if target != nobody [
      face target
      fd 1.75
      ;;show (word "Egyptian infantry " who " moving toward strategic location!")
    ]
  ][
    let nearby-israeli-tanks israeli-tanks in-radius 10
    let nearby-israeli-infantry infantry with [team = "israeli"] in-radius 12
    ifelse any? nearby-israeli-tanks or any? nearby-israeli-infantry [
      let nearest-enemy min-one-of (turtle-set nearby-israeli-tanks nearby-israeli-infantry) [distance myself]
      if nearest-enemy != nobody [
        set a "surround"
        face nearest-enemy
        fd 1.25
      ]
    ]
    [
      let israeli-captured patches in-radius 15 with [terrain-type = "chinese-farm" and captured-by = "israeli"]
      ifelse any? israeli-captured [
        face min-one-of israeli-captured [distance myself]
        fd 1.5
        if [terrain-type] of patch-here = "chinese-farm" [
          ask patch-here [
            set captured-by "egyptian"
            set pcolor green
          ]
        ]
      ]
      [
        ifelse [terrain-type] of patch-here != "chinese-farm" [
          move-toward-chinese-farm
        ]
        [
          ifelse random-float 1 < 0.6 [
            execute-action "defend"
          ]
          [
            execute-action a
            if random-float 1 < 0.15 [
              rt (random 180 - 90)
              fd 1.5
            ]
          ]
          if distance my-group-center > 8 [
            face my-group-center
            fd 1
          ]
        ]
      ]
    ]
  ]

  if action = "hold-position" and random-float 1 < 0.85 [
    set action "hold-position"
  ]

  let kills 0
  ask israeli-tanks in-radius 3 [
    if random-float 1 < hit-chance myself [
      penalize-death
      set kills kills + 1
    ]
  ]
  ask infantry with [team = "israeli"] in-radius 3 [
    if random-float 1 < hit-chance myself [
      penalize-death
      set kills kills + 1
    ]
  ]

  let s2 (list xcor ycor)
  let r compute-reward s s2

  set r (r + 50 * kills)
  if [terrain-type] of patch-here = "chinese-farm" and [captured-by] of patch-here = "israeli" [
    ifelse [is-strategic] of patch-here [
      set r r + 1500
      ;;show (word "Egyptian infantry " who " recaptured a strategic location!")
    ][
      set r r + 750
    ]
  ]

  update-q-table-egyptian s a r s2
end

;------------------------------------------------
; ACTION SELECTION & Q-VALUE LOOKUPS
;------------------------------------------------
to-report choose-action-israeli [s]
  if ticks < bridgehead-defend [
    if (random-float 1 < i-epsilon) [
      report one-of ["move-north" "move-south" "move-east" "move-west"]
    ]
    report max-arg-group s group-id "israeli"
  ]
  if ticks >= bridgehead-defend [
    if (random-float 1 < i-epsilon) [
      report one-of ["move-north" "move-south" "move-east" "move-west" "protect bridgehead"]
    ]
    report max-arg-group s group-id "israeli"
  ]
end

to-report choose-action-egyptian [s]
  if not unit-learning? [
    report one-of ["move-north" "move-south" "move-east" "move-west" "defend" "surround"]
  ]
  if (random-float 1 < e-epsilon) [
    report one-of ["move-north" "move-south" "move-east" "move-west" "defend" "surround"]
  ]
  report max-arg-group s group-id "egyptian"
end

to-report q-value-israeli-group [g s a]
  ;; high initial value for protect bridgehead
  report table:get-or-default (get-q-table-israeli g) (list s a) (ifelse-value (a = "protect bridgehead") [ 100000 ] [ 0 ])
end

to-report q-value-egyptian-group [g s a]
  let qtable get-q-table-egyptian g
  let entry filter [x -> (item 0 x = s and item 1 x = a)] qtable
  if empty? entry [ report 0 ]
  report last first entry
end

to-report max-arg-group [s g side]
  let actions []
  if side = "egyptian" [
    ifelse not egypt-attacking? [
      set actions ["move-north" "move-south" "move-east" "move-west" "defend" "surround"]
    ][
    set actions ["move-north" "move-south" "move-east" "move-west" "defend" "surround" "stop bridgehead"]
  ]
  ]
  if side = "israeli" [
  ifelse ticks < bridgehead-defend [
    set actions ["move-north" "move-south" "move-east" "move-west"]
  ] [
    set actions ["move-north" "move-south" "move-east" "move-west" "protect bridgehead"]
  ]
]
  let best-option first actions
  let best-value -99999
  foreach actions [ a ->
    let v ifelse-value (side = "israeli") [
      q-value-israeli-group g s a
    ] [
      q-value-egyptian-group g s a
    ]
    if v > best-value [
      set best-option a
      set best-value v
    ]
  ]
  report best-option
end

to-report q-value-egyptian [s a]
  let entry filter [x -> (item 0 x = s and item 1 x = a)] q-tables-egyptian
  if empty? entry [ report 0 ]
  report last first entry
end

to-report update-q-entry [table s a q-value]
  let new-table filter [row -> not (item 0 row = s and item 1 row = a)] table
  report lput (list s a q-value) new-table
end

;------------------------------------------------
; MOVEMENT & REWARD
;------------------------------------------------
to execute-action [a]
  if a = "move-north" [ set heading 0   fd 1 ]
  if a = "move-south" [ set heading 180 fd 1 ]
  if a = "move-east"  [ set heading 90  fd 1 ]
  if a = "move-west"  [ set heading 270 fd 1 ]

  if a = "defend" [
    let nearest-enemy min-one-of turtles with [ team = "israeli" ] [ distance myself ]
    if nearest-enemy != nobody [
      face nearest-enemy
      if distance nearest-enemy < 3 [ fd 1 ]
    ]
  ]

  if a = "surround" [
    let target min-one-of turtles with [ team = "israeli" ] [ distance myself ]
    if target != nobody [
      let long-attack-range 6
      if distance target <= long-attack-range [
        face target
        if random-float 1 < [hit-chance myself] of target [ ask target [ die ] ]
      ]
      if distance target > long-attack-range [
        set heading towards target
        fd 1.5
      ]
    ]
    if target = nobody [
  let israeli-captured patches in-radius 15 with [ terrain-type = "chinese-farm" and captured-by = "israeli" ]
  ifelse any? israeli-captured [
    face min-one-of israeli-captured [ distance myself ]
    fd 1.5
  ] [
    rt (random 90 - 45)
    fd 1
  ]
]
  ]

  ;; Egyptian action for bridgehead defense using the horizontal line
  if a = "stop bridgehead" [
    let bh-patch min-one-of bridgehead-zone [ distance myself ]
    face bh-patch
    fd 1.5
    if any? turtles with [ team = "israeli" ] in-radius 3 [
      ask turtles with [ team = "israeli" ] in-radius 3 [
        if random-float 1 < hit-chance myself [ penalize-death ]
      ]
    ]
  ]

  ;; Israeli action for protecting the bridgehead (available after tick 50)
  if a = "protect bridgehead" [
  let bh-patch min-one-of bridgehead-zone [ distance myself ]
  face bh-patch
  ifelse distance bh-patch > 2 [
    fd 1.5
  ] [
    rt (random 20 - 10)
  ]
]
end

to move-toward-chinese-farm
  let target chinese-farm-center
  let delta-x [pxcor] of target - xcor
  let delta-y [pycor] of target - ycor
  ifelse abs delta-x > abs delta-y [
    if delta-x > 0 [ set heading 90  fd 1 ]
    if delta-x < 0 [ set heading 270 fd 1 ]
  ]
  [
    if delta-y > 0 [ set heading 0   fd 1 ]
    if delta-y < 0 [ set heading 180 fd 1 ]
  ]
end

to-report compute-reward [s s2]
  let oldx item 0 s
  let newx item 0 s2
  let oldy item 1 s
  let newy item 1 s2
  let r 0

  if team = "israeli" [
    ;; existing Israeli reward calculations...
    let old-dist distance chinese-farm-center
    let new-dist sqrt (((newx - [pxcor] of chinese-farm-center) ^ 2) + ((newy - [pycor] of chinese-farm-center) ^ 2))
    set r r + ifelse-value (new-dist < old-dist) [10] [0]
    if [terrain-type] of patch newx newy = "chinese-farm" [
      set r r + 50
      if [is-strategic] of patch newx newy [
        set r r + (100 * [strategic-value] of patch newx newy)
      ]
    ]
    let nearby-enemies count (turtles in-radius 3) with [team = "egyptian"]
    set r r + (nearby-enemies * 20)
    let israeli-control israeli-farm-count
    let control-pct (israeli-control / count chinese-farm-patches) * 100
    set r r + (control-pct / 10)
  ]

  if team = "egyptian" [
    ;; existing Egyptian reward calculation...
    if [terrain-type] of patch newx newy = "chinese-farm" [
      set r r + 30
      if [is-strategic] of patch newx newy [
        set r r + (75 * [strategic-value] of patch newx newy)
      ]
    ]
    let nearby-enemies count (turtles in-radius 3) with [team = "israeli"]
    set r r + (nearby-enemies * 25)
    let egyptian-control egyptian-farm-count
    let control-pct (egyptian-control / count chinese-farm-patches) * 100
    set r r + (control-pct / 5)
    if [fortified?] of patch newx newy [
      set r r + 1500
    ]

    ;; NEW: Bridgehead zone bonus:
    if member? patch newx newy bridgehead-zone [
      ;; Base bonus of 1000 plus a time-dependent component.
      set r r + 1000 + (ticks * 20)
    ]
  ]

  report r
end

to update-q-table-israeli [s a r s2]
  let g group-id  ; use the turtle's group-id
  let next-action max-arg-group s2 g "israeli"
  let old-q q-value-israeli-group g s a
  let next-q q-value-israeli-group g s2 next-action
  let new-q (old-q + i-alpha * (r + i-gamma * next-q - old-q))

  ;; Boost the Q value if the action is "protect bridgehead"
  if a = "protect bridgehead" [
    ;; Add a bonus that grows over time
    set new-q new-q + (ticks * 50)
    ;; And if the unit is not actually in the bridgehead zone, apply a penalty
    if not [bridgehead?] of patch-here [
      set new-q new-q - 1000
    ]
  ]

  ;; Optional: boost Q value when on any strategic patch
  if [is-strategic] of patch-here [
    set new-q new-q * 1.25
  ]

  table:put (get-q-table-israeli g) (list s a) new-q
end

to update-q-table-egyptian [s a r s2]
  if not unit-learning? [ stop ]
  let g group-id  ; use the turtle's group-id for the Egyptian Q-table
  let next-action max-arg-group s2 g "egyptian"
  let old-q q-value-egyptian-group g s a
  let next-q q-value-egyptian-group g s2 next-action
  let new-q (old-q + e-alpha * (r + e-gamma * next-q - old-q))

  ; Bonus: boost Q-value for strategic patches (Egyptians value these even more)
  if [is-strategic] of patch-here [
    set new-q new-q * 1.3
  ]

  let qtable get-q-table-egyptian g
  let new-table update-q-entry qtable s a new-q
  set-q-table-egyptian g new-table
end

; Enhanced capture function that considers strategic locations
to capture-chinese-farm
  ;; Update bridgehead status tracking (keep this part the same)
  let israeli-bh-count count bridgehead-zone with [captured-by = "israeli"]
  let egyptian-bh-count count bridgehead-zone with [captured-by = "egyptian"]

  ifelse israeli-bh-count > egyptian-bh-count [
    set bridgehead-controlled-by "israeli"
  ] [
    if egyptian-bh-count > 0 [
      set bridgehead-controlled-by "egyptian"
    ]
  ]

  ;; Modify the Israeli capture section like this:
  ask turtles [
    if team = "israeli" [
      ask patch-here [
        if terrain-type = "chinese-farm" [
          if member? self bridgehead-zone and captured-by != "israeli" [
            set captured-by "israeli"
            set pcolor blue + 2 ;; Light blue for Israeli bridgehead
            set control-time 0
          ]
          if (not member? self bridgehead-zone) and captured-by != "israeli" [
            ifelse is-strategic [
              set captured-by "israeli"
              set pcolor orange
              set control-time 0
            ][
              set captured-by "israeli"
              set pcolor brown
            ]
          ]
        ]
      ]
    ]

    ;; Keep the Egyptian capture logic the same
    if team = "egyptian" [
      ask patch-here [
        if terrain-type = "chinese-farm" [
          if not fortified? [
            if member? self bridgehead-zone [
              set captured-by "egyptian"
              set pcolor turquoise ;; Egyptian bridgehead color stays turquoise
              set control-time 0
            ]
            if not member? self bridgehead-zone [
              ifelse is-strategic [
                set captured-by "egyptian"
                set pcolor turquoise
                set control-time 0
              ][
                set captured-by "egyptian"
                set pcolor green
              ]
            ]
          ]
        ]
      ]
    ]
  ]
end

; Enhanced to prioritize strategic locations
to reinforce-chinese-farm
  ;; --- Egyptian Tanks ---
  ask egyptian-tanks with [ group-mode = "scripts" ] [
    if egypt-attacking? [
      ifelse any? bridgehead-zone with [ captured-by != "egyptian" and distance myself <= 100 ] [
        let target min-one-of bridgehead-zone with [ captured-by != "egyptian" ] [ distance myself ]
        if target != nobody [
          face target
          fd 2  ; move faster toward the bridgehead
          ;show (word "Egyptian tank " who " moving to invade the bridgehead!")
        ]
      ] [
        ;; Fallback standard behavior if no bridgehead patch available
        ifelse any? turtles with [ team = "israeli" ] in-radius 5 [
          let target min-one-of turtles with [ team = "israeli" ] [ distance myself ]
          if target != nobody [
            face target
            fd 1
          ]
        ] [
          let israeli-patches patches in-radius 15 with [ terrain-type = "chinese-farm" and captured-by = "israeli" ]
          ifelse any? israeli-patches [
  face min-one-of israeli-patches [ distance myself ]
  fd 1.5
] [
  if random-float 1 < 0.2 [
    rt (random 90 - 45)
    fd 1
  ]
]
        ]
      ]
    ]
    if not egypt-attacking? [
      ;; Standard behavior before tick 20
      ifelse any? turtles with [ team = "israeli" ] in-radius 10 [
        let target min-one-of turtles with [ team = "israeli" ] [ distance myself ]
        if target != nobody [
          face target
          fd 1
        ]
      ] [
        let captured-patches patches in-radius 15 with [ terrain-type = "chinese-farm" and captured-by = "israeli" ]
        ifelse any? captured-patches [
  face min-one-of captured-patches [ distance myself ]
  fd 1.5
] [
  if random-float 1 < 0.2 [
    rt (random 90 - 45)
    fd 1
  ]
]
      ]
    ]
  ]

  ;; --- Egyptian Infantry ---
  ask infantry with [ team = "egyptian" and group-mode = "scripts" ] [
    if egypt-attacking? [
      ifelse any? bridgehead-zone with [ captured-by != "egyptian" and distance myself <= 100 ] [
        let target min-one-of bridgehead-zone with [ captured-by != "egyptian" ] [ distance myself ]
        if target != nobody [
          face target
          fd 1.5
          ;show (word "Egyptian infantry " who " invading the bridgehead!")
        ]
      ] [
        ;; Fallback behavior for infantry
        ifelse any? turtles with [ team = "israeli" ] in-radius 7 [
          let target min-one-of turtles with [ team = "israeli" ] [ distance myself ]
          if target != nobody [
            face target
            fd 1.25
          ]
        ] [
          let captured-patches patches in-radius 20 with [ terrain-type = "chinese-farm" and captured-by = "israeli" ]
          ifelse any? captured-patches [
  face min-one-of captured-patches [ distance myself ]
  fd 1.5
] [
  rt (random 40 - 20)
  fd 0.75
]
        ]
      ]
    ]
    if not egypt-attacking? [
      ;; Standard behavior before tick 20
      ifelse any? turtles with [ team = "israeli" ] in-radius 7 [
        let target min-one-of turtles with [ team = "israeli" ] [ distance myself ]
        if target != nobody [
          face target
          fd 1.25
        ]
      ] [
        let counterattack-range ifelse-value (egypt-order = 0) [ 15 ] [ 100 ]
        let captured-patches chinese-farm-patches with [ captured-by = "israeli" and distance myself <= counterattack-range ]
        ifelse any? captured-patches [
  face min-one-of captured-patches [ distance myself ]
  fd 1.5
] [
  rt (random 40 - 20)
  fd 0.75
]
      ]
    ]
  ]

  ;; Uncaptured strategic patches in the bridgehead, looked up once for all units
  let target-strategic (
  bridgehead-zone with [
    captured-by = "none" and
    is-strategic
  ]
)

  ;; Egyptian units in the bridgehead, looked up once because only Israeli units move below
  let egyptians-inside turtles with [ team = "egyptian" and [bridgehead?] of patch-here ]

  ask turtles with [ team = "israeli" and israel-mode = "class rules" ] [
  ;; Priority 1: Defend bridgehead if owned and under threat (after tick 50)
  if ticks >= bridgehead-defend and [bridgehead?] of patch-here and [captured-by] of patch-here = "israeli" [
    let egyptian-threat egyptians-inside with [ distance myself < 50 ]  ;; Threat radius
    if any? egyptian-threat [
      let threat min-one-of egyptian-threat [distance myself]
      face threat
      fd 1.5  ;; Faster defensive response
      ;;show (word "Israeli unit " who " defending bridgehead against Egyptians!")
    ]
  ]

  ;; Priority 2: Capture strategic locations (original logic)
  ;; Only proceed if not currently defending bridgehead
  if (not any? egyptians-inside) or ticks < 30 [
    if any? target-strategic with [distance myself <= 100] [
      let target min-one-of target-strategic [ distance myself ]
      if target != nobody and random-float 1 < 0.7 [
        face target
        fd 1.75
        ;;show (word "Israeli unit " who " moving to capture strategic location!")
      ]
    ]
  ]

  ;; Priority 3: Reinforce bridgehead if not captured yet
  if ticks >= bridgehead-defend and [captured-by] of one-of bridgehead-zone != "israeli" [
    let closest-bridgehead min-one-of bridgehead-zone [distance myself]
    if distance closest-bridgehead < 100 [  ;; Only respond if reasonably close
      face closest-bridgehead
      fd 2.0  ;; Fast movement to bridgehead
      ;;show (word "Israeli unit " who " rushing to capture bridgehead!")
    ]
  ]
]
end

;; Chance that shooter hits this unit (called by the unit being shot at).
;; - A unit on a strategic location its own side holds is harder to hit. The forts
;;   there count as Egyptian until Israel captures them, because Egyptian units
;;   never mark a fortified patch as captured.
;; - An Egyptian unit shooting from a fortified patch is twice as accurate.
to-report hit-chance [shooter]
  let chance (ifelse-value ([team] of shooter = "israeli") [ israeli-accuracy ] [ egyptian-accuracy ]) / 100
  let holder [captured-by] of patch-here
  let own-fort? team = "egyptian" and [fortified?] of patch-here and holder != "israeli"
  if [is-strategic] of patch-here and (holder = team or own-fort?) [
    set chance chance * (1 - [defensive-bonus] of patch-here)
  ]
  if [team] of shooter = "egyptian" and [fortified?] of ([patch-here] of shooter) [
    set chance min (list 1 (chance * 2))
  ]
  ;; Troops still in the ditches they started in are harder to hit
  if dug-in? = true and distance post <= 2 [ set chance chance * (1 - ditch-cover / 100) ]
  report chance
end

; NEW: Add a function to initialize the strategic values and defensive bonuses
to setup-patch-properties
  ; Need to be called after setup-strategic-locations in the setup procedure

  ; Initialize strategic values for existing strategic locations
  ask patches with [is-strategic] [
    ; If not already set, give default values
    if strategic-value = 0 [set strategic-value 5]  ; Default medium value
    if defensive-bonus = 0 [set defensive-bonus 0.2]  ; Default small bonus

    ; Initialize control time
    set control-time 0
  ]
end

to-report my-group-center
  let mates turtles with [group-id = [group-id] of myself]
  if any? mates [
    let avg-x mean [xcor] of mates
    let avg-y mean [ycor] of mates
    report patch avg-x avg-y
  ]
  report patch-here
end


to ensure-q-table-israeli [g]
  while [g >= length q-tables-israeli] [
    set q-tables-israeli lput table:make q-tables-israeli  ;; keyed by [position action]
  ]
end

to-report get-q-table-israeli [g]
  ensure-q-table-israeli g
  report item g q-tables-israeli
end

to ensure-q-table-egyptian [g]
  while [g >= length q-tables-egyptian] [
    set q-tables-egyptian lput [] q-tables-egyptian
  ]
end

to-report get-q-table-egyptian [g]
  ensure-q-table-egyptian g
  report item g q-tables-egyptian
end

to set-q-table-egyptian [g new-table]
  ensure-q-table-egyptian g
  set q-tables-egyptian replace-item g q-tables-egyptian new-table
end

to penalize-death
  ;; Use stored last-state and last-action if available, otherwise use current state and action
  let s (ifelse-value (is-list? last-state and not empty? last-state) [ last-state ] [ (list xcor ycor) ])
  let a (ifelse-value (is-string? last-action and last-action != "") [ last-action ] [ action ])
  let s2 (list xcor ycor)  ;; Next state is current (dead) position
  if team = "israeli" [
    update-q-table-israeli s a -1000 s2
  ]
  if team = "egyptian" [
    update-q-table-egyptian s a -1000 s2
  ]
  die
end

;------------------------------------------------
; ROADS TO THE CROSSING
;   Israel needed Tirtur or Akavish open to bring bridges and supplies to the canal.
;   Both run from the junction east of the farm to the crossing by the Great Bitter Lake.
;------------------------------------------------
to setup-roads
  let tirtur [[284 313] [277 325] [272 335] [263 323] [251 314] [239 303] [227 294] [215 285] [203 275] [191 266] [179 255] [168 248]]
  let akavish [[284 313] [272 307] [260 297] [250 285] [244 273] [237 261] [231 249] [227 237] [224 225] [222 222] [212 223] [203 235] [191 244] [179 247] [168 248]]
  ask patches [ set tirtur-distance 999 set akavish-distance 999 ]
  ask patches with [ pxcor > 135 and pxcor < 320 and pycor > 185 and pycor < 370 ] [
    set tirtur-distance distance-to-route tirtur
    set akavish-distance distance-to-route akavish
  ]
  set tirtur-line patches with [ tirtur-distance <= 1 ]
  set akavish-line patches with [ akavish-distance <= 1 ]
end

to-report distance-to-route [route]  ;; patch reporter: distance to the nearest stretch of the route
  let best 999
  foreach range (length route - 1) [ i ->
    let x1 first item i route  let y1 last item i route
    let run-x first item (i + 1) route - x1  let run-y last item (i + 1) route - y1
    let along max (list 0 min (list 1 (((pxcor - x1) * run-x + (pycor - y1) * run-y) / (run-x ^ 2 + run-y ^ 2))))
    set best min (list best sqrt ((pxcor - x1 - along * run-x) ^ 2 + (pycor - y1 - along * run-y) ^ 2))
  ]
  report best
end

;; A road is closed while at least 5 Egyptian units are within 10 patches of it
to-report tirtur-open?
  report count turtles with [ team = "egyptian" and tirtur-distance <= 10 ] < 5
end

to-report akavish-open?
  report count turtles with [ team = "egyptian" and akavish-distance <= 10 ] < 5
end

;; Israel's real aim: hold at least half of the bridgehead area, with a road to it open
to-report israel-supplied?
  report (count bridgehead-zone with [captured-by = "israeli"]) >= (count bridgehead-zone) / 2
    and (tirtur-open? or akavish-open?)
end

;------------------------------------------------
; TWO-LAYER LEARNING
;   Commander: every commander-turn ticks, picks an order for the whole army.
;   Squads: every 5 ticks, pick an action, or follow the order.
;   The commander is rewarded for keeping Israel's bridgehead unsupplied, or for
;   limiting the farm ground Israel holds (see commander-goal). Squads are
;   rewarded for carrying out the order and for kills, and penalised for losses.
;------------------------------------------------
to forget-learning
  set commander-q n-values 54 [ [0 0 0 0] ]
  set group-q n-values 30 [ [0 0 0 0 0] ]
  set israel-commander-q n-values 54 [ [0 0 0] ]
  set israel-group-q n-values 24 [ [0 0 0 0 0] ]
end

;; Squads of about 25. Also called when reinforcements arrive; existing squads keep their number.
to setup-squads
  if squad-count = 0 [
    set squad-action [] set squad-state [] set squad-x [] set squad-y []
    set squad-ground [] set squad-size [] set squad-kills [] set squad-side []
    ask turtles [ set squad -1 ]
  ]
  let newcomers turtles with [ squad = -1 ]
  ask newcomers [
    set post patch-here
    if team = "egyptian" [ set post-ground chinese-farm-patches with [ distance [post] of myself <= 15 ] ]
  ]
  let egyptians newcomers with [ team = "egyptian" ]
  foreach remove-duplicates sort [group-id] of egyptians [ g ->
    make-squads "egyptian" sort egyptians with [ group-id = g ] ]
  ;; Israeli groups have only 5 units, so join neighbouring groups of the same kind
  let israelis newcomers with [ team = "israeli" ]
  foreach list true false [ tanks? ->
    foreach list true false [ east? ->
      make-squads "israeli" sort-on [group-id] israelis with [ (breed = israeli-tanks) = tanks? and (xcor > 275) = east? ] ] ]
end

to make-squads [side members]
  if empty? members [ stop ]
  let n max (list 1 round (length members / 25))
  foreach range (length members) [ i -> ask item i members [ set squad squad-count + floor (i * n / length members) ] ]
  set squad-count squad-count + n
  repeat n [
    set squad-side lput side squad-side
    set squad-action lput -1 squad-action
    set squad-state lput -1 squad-state
    set squad-x lput 0 squad-x
    set squad-y lput 0 squad-y
    set squad-ground lput 0 squad-ground
    set squad-size lput 0 squad-size
    set squad-kills lput 0 squad-kills
  ]
end

;; How far one experience moves a side's scores, for its commander and its groups alike
to-report step-size-for [side usual]
  report min list 1 (usual * ifelse-value (side = "israeli") [ israel-learning-speed ] [ egypt-learning-speed ])
end

;; How often a side tries something other than its best choice
to-report side-exploration [side]
  report min list 1 (exploration * ifelse-value (side = "israeli") [ israel-openness ] [ egypt-openness ])
end

to-report side-learning? [side]
  report learning-side = "both" or learning-side = side
end

;; ---- Commander ----
to-report commander-situation
  let held (count bridgehead-zone with [captured-by = "israeli"]) / count bridgehead-zone
  let a ifelse-value (held < 0.1) [ 0 ] [ ifelse-value (held < 0.4) [ 1 ] [ 2 ] ]
  let ratio (count turtles with [team = "egyptian"]) / max (list 1 count turtles with [team = "israeli"])
  let b ifelse-value (ratio < 0.8) [ 0 ] [ ifelse-value (ratio <= 1.25) [ 1 ] [ 2 ] ]
  let c ifelse-value (ticks < 50) [ 0 ] [ ifelse-value (ticks < 100) [ 1 ] [ 2 ] ]
  ;; When the goal is the roads, the commander also sees whether Israel is supplied right now
  let d ifelse-value (commander-goal = "roads" and israel-supplied?) [ 1 ] [ 0 ]
  report d * 27 + a * 9 + b * 3 + c
end

to commander-decides
  let s commander-situation
  if ticks > 0 and learn-from = "each order" [ commander-learns max item s commander-q ]
  set commander-state s
  set commander-ground israeli-farm-count
  set commander-road-ticks road-open-ticks
  set commander-tanks-lost egypt-tanks-lost
  set egypt-order ifelse-value (egypt-plan = "random commander" or (learn-commander? and side-learning? "egyptian" and random-float 1 < side-exploration "egyptian"))
    [ random 4 ]
    [ best-index item s commander-q ]
  set egypt-orders-given lput (list s egypt-order road-open-ticks israeli-farm-count egypt-tanks-lost) egypt-orders-given
end

;; Reward since the last order, depending on commander-goal:
;; - "roads": minus the share of a turn in which Israel had a supplied bridgehead
;; - "farm": percent of the farm that Israel lost (or minus what it gained)
to commander-learns [future]
  if not learn-commander? or not side-learning? "egyptian" [ stop ]
  let r ifelse-value (commander-goal = "roads")
    [ (commander-road-ticks - road-open-ticks) / commander-turn ]
    [ (commander-ground - israeli-farm-count) / count chinese-farm-patches * 100 ]
  set r r - tank-loss-penalty commander-tanks-lost * 100 / commander-turn
  let q item egypt-order item commander-state commander-q
  let new-q q + step-size-for "egyptian" 0.1 * (r + 0.95 * future - q)
  set commander-q replace-item commander-state commander-q
    (replace-item egypt-order (item commander-state commander-q) new-q)
end

;; What Egypt's commander loses for tanks destroyed since "before" of them had been lost.
;; At tank-care 1, losing every tank costs as much as Israel being supplied for a whole
;; 200-tick battle, which is 2 on the scale of the road reward. At 0, tanks don't count.
to-report tank-loss-penalty [before]
  report tank-care * 2 * (egypt-tanks-lost - before) / max (list 1 egypt-tanks-ever)
end

to-report egypt-tanks-lost
  report egypt-tanks-ever - count egyptian-tanks
end

;; ---- Israel's commander ----
;; Works like Egypt's. Orders: 0 hold the starting posts, 1 take and hold the bridgehead,
;; 2 clear Egyptian units off the roads. Rewarded for the time its bridgehead is supplied.
to israel-commander-decides
  let s commander-situation
  if ticks > 0 and learn-from = "each order" [ israel-commander-learns max item s israel-commander-q ]
  set israel-state s
  set israel-road-ticks road-open-ticks
  set israel-order ifelse-value (israel-mode = "random" or (learn-commander? and side-learning? "israeli" and random-float 1 < side-exploration "israeli"))
    [ random 3 ]
    [ best-index item s israel-commander-q ]
  set israel-orders-given lput (list s israel-order road-open-ticks israeli-farm-count) israel-orders-given
end

to israel-commander-learns [future]
  if not learn-commander? or not side-learning? "israeli" [ stop ]
  let r (road-open-ticks - israel-road-ticks) / commander-turn
  let row item israel-state israel-commander-q
  let q item israel-order row
  set israel-commander-q replace-item israel-state israel-commander-q
    (replace-item israel-order row (q + step-size-for "israeli" 0.1 * (r + 0.95 * future - q)))
end

to-report road-blockers
  report turtles with [ team = "egyptian" and (tirtur-distance <= 10 or akavish-distance <= 10) ]
end

;; At the end of a practice battle.
;; - "each order": the last order gets its reward
;; - "whole battle" (Monte Carlo): every order is scored on all that happened from then to the end
to commanders-finish
  if learn-from = "each order" [
    if egypt-plan = "commander" or egypt-plan = "random commander" [ commander-learns 0 ]
    if israel-mode != "class rules" [ israel-commander-learns 0 ]
    stop
  ]
  if not learn-commander? [ stop ]
  if side-learning? "egyptian" [
    foreach egypt-orders-given [ given ->
      let result ifelse-value (commander-goal = "roads")
        [ (item 2 given - road-open-ticks) / 100 ]
        [ (item 3 given - israeli-farm-count) / count chinese-farm-patches * 100 ]
      set result result - tank-loss-penalty item 4 given
      set commander-q score-order "egyptian" commander-q item 0 given item 1 given result ]
  ]
  if side-learning? "israeli" [
    foreach israel-orders-given [ given ->
      set israel-commander-q score-order "israeli" israel-commander-q item 0 given item 1 given ((road-open-ticks - item 2 given) / 100) ]
  ]
end

to-report score-order [side table s a result]
  let row item s table
  let q item a row
  report replace-item s table (replace-item a row (q + step-size-for side 0.2 * (result - q)))
end

;; ---- Squads ----
;; For Israel, action 2 is take the nearest bridgehead ground and 3 is fall back to the starting post
;; Actions: 0 stay, 1 attack the nearest enemy, 2 retake the nearest lost ground,
;; 3 fall back to the nearest fort, 4 choose to follow the commander's order, -1 made to follow it
to squads-decide
  if ticks mod 5 != 0 [ stop ]
  set squad-road-share (road-open-ticks - squad-road-ticks) / 5
  set squad-road-ticks road-open-ticks
  let choices ifelse-value groups-can-follow? [ 5 ] [ 4 ]
  foreach range squad-count [ g ->
    let side item g squad-side
    let israeli? side = "israeli"
    let mode ifelse-value israeli? [ israel-mode ] [ group-mode ]
    if mode != "scripts" and mode != "class rules" [
      let members turtles with [ squad = g ]
      let old-state item g squad-state
      let s -1
      if any? members [
        let cx mean [xcor] of members
        let cy mean [ycor] of members
        let enemies count turtles with [ team != side and distancexy cx cy <= 20 ]
        let threat ifelse-value (enemies = 0) [ 0 ] [ ifelse-value (enemies < count members) [ 1 ] [ 2 ] ]
        let ground ground-to-take side cx cy
        set s (ifelse-value israeli? [ israel-order ] [ egypt-order ]) * 6 + threat * 2 + (ifelse-value (ground > 0) [ 1 ] [ 0 ])
        let row sublist (item s (ifelse-value israeli? [ israel-group-q ] [ group-q ])) 0 choices
        squad-learns g (count members) (max row)
        set squad-x replace-item g squad-x cx
        set squad-y replace-item g squad-y cy
        set squad-ground replace-item g squad-ground ground
        set squad-size replace-item g squad-size count members
        set squad-kills replace-item g squad-kills 0
        let a ifelse-value (random-float 100 < (ifelse-value israeli? [ israel-obedience ] [ obedience ])) [ -1 ] [
          ifelse-value (mode = "random" or (learn-groups? and side-learning? side and random-float 1 < side-exploration side))
            [ random choices ] [ best-index row ] ]
        set squad-action replace-item g squad-action a
      ]
      if s = -1 and old-state != -1 [ squad-learns g 0 0 ]  ;; the squad was wiped out
      set squad-state replace-item g squad-state s
    ]
  ]
end

;; Egypt: farm ground lost to Israel nearby. Israel: bridgehead ground it doesn't hold nearby.
to-report ground-to-take [side x y]
  ifelse side = "israeli"
    [ report count bridgehead-zone with [ captured-by != "israeli" and distancexy x y <= 20 ] ]
    [ report count chinese-farm-patches with [ captured-by = "israeli" and distancexy x y <= 20 ] ]
end

;; How well the squad carried out its order since its last decision, from -1 to 1
;;   hold: stayed within 10 patches; attack: got up to 10 patches closer to the bridgehead, or is in it
;;   block the roads (Egypt): within 10 patches of the squad's road, or got closer to it
;;   clear the roads (Israel): got closer to the nearest road blocker, or none are left
;;   counterattack or no commander: won back lost ground around where it was
;; Under a block order, even squads take Tirtur and odd squads take Akavish
to-report squad-road [g]
  report ifelse-value (g mod 2 = 0) [ tirtur-line ] [ akavish-line ]
end

to-report squad-road-distance [g]  ;; patch reporter
  report ifelse-value (g mod 2 = 0) [ tirtur-distance ] [ akavish-distance ]
end

to-report order-progress [g survivors]
  if survivors = 0 [ report 0 ]
  let given floor ((item g squad-state) / 6)
  let side item g squad-side
  let members turtles with [ squad = g ]
  let cx mean [xcor] of members
  let cy mean [ycor] of members
  let oldx item g squad-x
  let oldy item g squad-y
  if side = "israeli" and given = 2 [
    let blockers road-blockers
    if not any? blockers [ report 1 ]
    let before min [distancexy oldx oldy] of blockers
    let now min [distancexy cx cy] of blockers
    report ifelse-value (now < 3) [ 1 ] [ max (list -1 min (list 1 ((before - now) / 10))) ]
  ]
  if side = "egyptian" and given = 3 [
    let before min [distancexy oldx oldy] of squad-road g
    let now min [distancexy cx cy] of squad-road g
    report ifelse-value (now <= 10) [ 1 ] [ max (list -1 min (list 1 ((before - now) / 10))) ]
  ]
  if given = 0 [
    report ifelse-value (sqrt ((cx - oldx) ^ 2 + (cy - oldy) ^ 2) <= 10) [ 1 ] [ 0 ]
  ]
  if given = (ifelse-value (side = "israeli") [ 1 ] [ 2 ]) [
    let before min [distancexy oldx oldy] of bridgehead-zone
    let now min [distancexy cx cy] of bridgehead-zone
    report ifelse-value (now < 3) [ 1 ] [ max (list -1 min (list 1 ((before - now) / 10))) ]
  ]
  report max (list -1 min (list 1 ((item g squad-ground - ground-to-take side oldx oldy) / 10)))
end

;; How much the squad helps with the road, from -1 to 1 for Egypt and 0 to 2 for Israel:
;; the side's result over the last 5 ticks (Israel supplied or not), plus the share of the squad
;; that is within 10 patches of a road or, for Israel, in the bridgehead area
to-report road-progress [g survivors]
  let israeli? item g squad-side = "israeli"
  let helping 0
  if survivors > 0 [
    set helping (count turtles with [ squad = g and (tirtur-distance <= 10 or akavish-distance <= 10
      or (israeli? and [bridgehead?] of patch-here)) ]) / survivors
  ]
  report helping + ifelse-value israeli? [ squad-road-share ] [ 0 - squad-road-share ]
end

;; Reward: carrying out the order or helping with the road (group-goal), plus kills and minus losses at 0.2 each
to squad-learns [g survivors future]
  let s item g squad-state
  let a item g squad-action
  let israeli? item g squad-side = "israeli"
  if not learn-groups? or not side-learning? item g squad-side or s = -1 or a = -1 [ stop ]
  let r (ifelse-value (group-goal = "roads") [ road-progress g survivors ] [ order-progress g survivors ]) + (item g squad-kills - (item g squad-size - survivors)) / 5
  let table ifelse-value israeli? [ israel-group-q ] [ group-q ]
  let q item a item s table
  set table replace-item s table (replace-item a (item s table) (q + step-size-for (item g squad-side) 0.05 * (r + 0.9 * future - q)))
  ifelse israeli? [ set israel-group-q table ] [ set group-q table ]
end

;; One squad member moves up to speed patches, then shoots at everyone in range
to squad-member-act [speed shooting-range]
  let a item squad squad-action
  if a = -1 or a = 4 [ set a item egypt-order [5 2 4 6 0] ]
  let target nobody
  if a = 5 [  ;; hold: retake ground lost within 15 patches of the post, otherwise return to it
    if dug-in? != true [ set target min-one-of post-ground with [ captured-by = "israeli" ] [ distance myself ] ]
    if target = nobody [ set target post ]
  ]
  if a = 6 [  ;; block: go to the squad's road, but dug-in troops already next to a road keep their ditch
    ifelse dug-in? = true and [ min list tirtur-distance akavish-distance ] of post <= 10
      [ set target post ]
      [ if [ squad-road-distance [squad] of myself ] of patch-here > 3 [ set target min-one-of squad-road squad [ distance myself ] ] ]
  ]
  if a = 1 [
    set target min-one-of turtles with [ team = "israeli" ] [ distance myself ]
    if target != nobody and distance target <= shooting-range [ set target nobody ]
  ]
  if a = 2 [ set target min-one-of israeli-farm-ground [ distance myself ] ]
  if a = 3 [ set target min-one-of strategic-locations [ distance myself ] ]
  if a = 4 [ set target min-one-of open-to-egypt [ distance myself ] ]
  if target != nobody and distance target > 0 [
    face target
    fd min (list speed distance target)
  ]
  let kills 0
  ask turtles with [ team = "israeli" ] in-radius shooting-range [
    if random-float 1 < hit-chance myself [
      set kills kills + 1
      penalize-death
    ]
  ]
  set squad-kills replace-item squad squad-kills (item squad squad-kills + kills)
end

to-report best-index [values]
  let best max values
  report one-of filter [ i -> item i values = best ] range length values
end

to israeli-squad-member-act [speed shooting-range]
  let a item squad squad-action
  if a = -1 or a = 4 [ set a item israel-order [3 2 5] ]
  let target nobody
  if a = 1 [ set target min-one-of turtles with [ team = "egyptian" ] [ distance myself ] ]
  if a = 5 [
    set target min-one-of road-blockers [ distance myself ]
    if target = nobody [ set a 2 ]
  ]
  if (a = 1 or a = 5) and target != nobody and distance target <= shooting-range [ set target nobody ]
  if a = 2 [ set target min-one-of open-to-israel [ distance myself ] ]
  if a = 3 [ set target post ]
  if target != nobody and distance target > 0 [
    face target
    fd min (list speed distance target)
  ]
  let kills 0
  ask turtles with [ team = "egyptian" ] in-radius shooting-range [
    if random-float 1 < hit-chance myself [
      set kills kills + 1
      penalize-death
    ]
  ]
  set squad-kills replace-item squad squad-kills (item squad squad-kills + kills)
end

;; ---- Practice ----
;; Fight n battles of 200 ticks. Exploration falls steadily from 100% to 10%.
to practise [n]
  practise-from n 1
end

;; The same, with a lower starting exploration, to refine what is already learned
to practise-from [n start]
  foreach range n [ i ->
    set exploration start - (start - 0.1) * i / max (list 1 (n - 1))
    setup
    repeat 200 [ go ]
    set israeli-farm-count count chinese-farm-patches with [captured-by = "israeli"]
    commanders-finish
    print (word "Practice " (i + 1) " Israel holds " israeli-farm-count " Egypt units " count turtles with [team = "egyptian"] " Israel units " count turtles with [team = "israeli"] " supplied ticks " road-open-ticks)
  ]
  set exploration 0
end

to save-learning [file]
  if file-exists? file [ file-delete file ]
  file-open file
  file-write commander-q
  file-write group-q
  file-write israel-commander-q
  file-write israel-group-q
  file-close
end

to load-learning [file]
  file-open file
  set commander-q file-read
  ;; Tables saved before the road goal have 27 situations
  if length commander-q = 27 [ set commander-q sentence commander-q n-values 27 [ [0 0 0] ] ]
  set group-q file-read
  ;; Tables saved before the block order: never pick it, and move the no-commander rows down
  if length first commander-q = 3 [
    set commander-q map [ row -> lput (min row - 1) row ] commander-q
    set group-q (sentence sublist group-q 0 18 n-values 6 [ [0 0 0 0] ] sublist group-q 18 24)
  ]
  ;; Older files hold only Egypt's tables
  ifelse file-at-end? [
    set israel-commander-q n-values 54 [ [0 0 0] ]
    set israel-group-q n-values 24 [ [0 0 0 0 0] ]
  ] [
    set israel-commander-q file-read
    set israel-group-q file-read
  ]
  ;; Tables saved before groups could choose to follow the order
  if length first group-q = 4 [ set group-q map [ row -> lput 0 row ] group-q ]
  if length first israel-group-q = 4 [ set israel-group-q map [ row -> lput 0 row ] israel-group-q ]
  file-close
end

to focused-epsilon-search
  ;; Fixed parameters for other variables
  set e-alpha 0.5  ;; Fixed learning rate
  set e-gamma 0.5  ;; Fixed discount factor

  ;; Exploration values to test
  let epsilon-values [0.1 0.3 0.5 0.7 0.9]
  let results []

  foreach epsilon-values [ ee ->
    set e-epsilon ee
    let trial-results []

    repeat 5 [
      ;; 1. SETUP - but don't record initial counts yet
      setup

      ;; 2. RECORD INITIAL COUNTS AFTER SETUP BUT BEFORE SIMULATION
      let initial-israeli-tanks count israeli-tanks
      let initial-egyptian-tanks count egyptian-tanks
      let initial-israeli-inf count infantry with [team = "israeli"]
      let initial-egyptian-inf count infantry with [team = "egyptian"]

      ;; 3. RUN SIMULATION
      repeat 150 [ go ]

      ;; 4. CALCULATE LOSSES (current count is automatically post-simulation)
      let israeli-tanks-lost (initial-israeli-tanks - count israeli-tanks)
      let egyptian-tanks-lost (initial-egyptian-tanks - count egyptian-tanks)
      let israeli-inf-lost (initial-israeli-inf - count infantry with [team = "israeli"])
      let egyptian-inf-lost (initial-egyptian-inf - count infantry with [team = "egyptian"])

      let bh-total count bridgehead-zone
      let bh-israeli count bridgehead-zone with [captured-by = "israeli"]
      let bh-egyptian count bridgehead-zone with [captured-by = "egyptian"]
      let bh-israeli-pct (bh-israeli / max (list 1 bh-total)) * 100
      let bh-egyptian-pct (bh-egyptian / max (list 1 bh-total)) * 100

      let cf-total count chinese-farm-patches
      let cf-israeli count chinese-farm-patches with [captured-by = "israeli"]
      let cf-egyptian count chinese-farm-patches with [captured-by = "egyptian"]
      let cf-israeli-pct (cf-israeli / max (list 1 cf-total)) * 100
      let cf-egyptian-pct (cf-egyptian / max (list 1 cf-total)) * 100

      set trial-results lput (list
        israeli-tanks-lost egyptian-tanks-lost
        israeli-inf-lost egyptian-inf-lost
        bh-israeli-pct bh-egyptian-pct
        cf-israeli-pct cf-egyptian-pct
      ) trial-results
    ]

    set results lput (list ee trial-results) results
    print (word "Completed epsilon = " ee " with results: " trial-results)
  ]

  ;; Print final results
  print "Final Results:"
  foreach results [ r ->
    let ee item 0 r
    let trials item 1 r
    print (word "Epsilon: " ee " Results: " trials)
  ]

  ;; Calculate and print averages for each epsilon
  print "Averages:"
  foreach results [ r ->
    let ee item 0 r
    let trials item 1 r

    ;; Calculate averages across all metrics
    let avg-israeli-tanks-lost mean map [ t -> item 0 t ] trials
    let avg-egyptian-tanks-lost mean map [ t -> item 1 t ] trials
    let avg-israeli-inf-lost mean map [ t -> item 2 t ] trials
    let avg-egyptian-inf-lost mean map [ t -> item 3 t ] trials
    let avg-bh-israeli-pct mean map [ t -> item 4 t ] trials
    let avg-bh-egyptian-pct mean map [ t -> item 5 t ] trials
    let avg-cf-israeli-pct mean map [ t -> item 6 t ] trials
    let avg-cf-egyptian-pct mean map [ t -> item 7 t ] trials

    print (word "Epsilon: " ee)
    print (word "  Avg Israeli tanks lost: " avg-israeli-tanks-lost)
    print (word "  Avg Egyptian tanks lost: " avg-egyptian-tanks-lost)
    print (word "  Avg Israeli infantry lost: " avg-israeli-inf-lost)
    print (word "  Avg Egyptian infantry lost: " avg-egyptian-inf-lost)
    print (word "  Avg Bridgehead % Israeli: " avg-bh-israeli-pct)
    print (word "  Avg Bridgehead % Egyptian: " avg-bh-egyptian-pct)
    print (word "  Avg Chinese Farm % Israeli: " avg-cf-israeli-pct)
    print (word "  Avg Chinese Farm % Egyptian: " avg-cf-egyptian-pct)
  ]
end


to check-win-condition
  ;; Calculate control percentages
  let bh-total count bridgehead-zone
  let bh-israeli count bridgehead-zone with [captured-by = "israeli"]
  let bh-egyptian count bridgehead-zone with [captured-by = "egyptian"]
  let bh-israeli-pct bh-israeli / max (list 1 bh-total)  ;; Avoid division by zero
  let bh-egyptian-pct bh-egyptian / max (list 1 bh-total)

  let cf-total count chinese-farm-patches
  let cf-israeli count chinese-farm-patches with [captured-by = "israeli"]
  let cf-egyptian count chinese-farm-patches with [captured-by = "egyptian"]
  let cf-israeli-pct cf-israeli / max (list 1 cf-total)
  let cf-egyptian-pct cf-egyptian / max (list 1 cf-total)

  ;; Calculate unit strengths
  let israeli-tank-strength count israeli-tanks
  let egyptian-tank-strength count egyptian-tanks
  let israeli-inf-strength count infantry with [team = "israeli"]
  let egyptian-inf-strength count infantry with [team = "egyptian"]

  ;; Win Condition 1: Total elimination
  if israeli-tank-strength + israeli-inf-strength = 0 [
    show "Egyptian Decisive Victory: All Israeli forces eliminated!"
    set battle-over? true
    stop
  ]
  if egyptian-tank-strength + egyptian-inf-strength = 0 [
    show "Israeli Decisive Victory: All Egyptian forces eliminated!"
    set battle-over? true
    stop
  ]

  ;; Win Condition 1b: a side with fewer than 10 tanks after tick 100 is beaten
  if ticks > 100 and (israeli-tank-strength < 10 or egyptian-tank-strength < 10) [
    ifelse israeli-tank-strength < 10 and egyptian-tank-strength < 10 [
      show "Draw: Both sides are down to fewer than 10 tanks!"
    ] [
      ifelse israeli-tank-strength < 10
        [ show "Egyptian Victory: Israel has fewer than 10 tanks left!" ]
        [ show "Israeli Victory: Egypt has fewer than 10 tanks left!" ]
    ]
    set battle-over? true
    stop
  ]

  ;; Win Condition 2: Bridgehead dominance (after tick 50)
  if ticks > 200 [
    ;; Israeli Victory Conditions
    if bh-israeli-pct > 0.75 and cf-israeli-pct > 0.5 [
      show "Israeli Major Victory: Secured bridgehead and majority of Chinese Farm!"
      set battle-over? true
      stop
    ]
    if bh-israeli-pct > 0.9 [
      show "Israeli Bridgehead Victory: Total bridgehead control achieved!"
      set battle-over? true
      stop
    ]

    ;; Egyptian Victory Conditions
    if bh-egyptian-pct > 0.6 and cf-egyptian-pct > 0.4 [
      show "Egyptian Major Victory: Maintained bridgehead and significant farm control!"
      set battle-over? true
      stop
    ]
    if bh-egyptian-pct > 0.75 and israeli-tank-strength < (0.3 * egyptian-tank-strength) [
      show "Egyptian Attrition Victory: Bridgehead control with enemy forces depleted!"
      set battle-over? true
      stop
    ]
  ]

  ;; Win Condition 3: Stalemate/time-based (after tick 150)
  if ticks > 400 [
    if abs (bh-israeli-pct - bh-egyptian-pct) < 0.2 and abs (cf-israeli-pct - cf-egyptian-pct) < 0.3 [
      if bh-israeli-pct > bh-egyptian-pct [
        show "Marginal Israeli Victory: Stalemate but slight advantage in bridgehead!"
      ]
      if bh-egyptian-pct > bh-israeli-pct [
        show "Marginal Egyptian Victory: Stalemate but slight advantage in bridgehead!"
      ]
      if bh-israeli-pct = bh-egyptian-pct [
        show "Draw: Neither side achieved decisive advantage!"
      ]
      set battle-over? true
      stop
    ]
  ]
end

to setup-fortified-lines
  ;; border-thickness is 3 patches.
  let border-thickness 3
  ;; The outer fortified square extends 3 patches beyond the strategic block.
  ;; For a strategic center at (cx,cy), the strategic block covers:
  ;;    x from (cx-1) to (cx+1) and y from (cy-1) to (cy+1)
  ;; The outer boundary will be:
  ;;    x from (cx - 1 - border-thickness) to (cx + 1 + border-thickness)
  ;;    y from (cy - 1 - border-thickness) to (cy + 1 + border-thickness)
  let strategic-centers [[210 370] [200 380] [200 360]]
  foreach strategic-centers [ sc ->
    let cx item 0 sc
    let cy item 1 sc
    let x-min (cx - 2 - border-thickness)  ; = cx - 4
    let x-max (cx + 2 + border-thickness)  ; = cx + 4
    let y-min (cy - 2 - border-thickness)  ; = cy - 4
    let y-max (cy + 2 + border-thickness)  ; = cy + 4
    ;; Fortify all patches in that square that are NOT in the inner strategic block.
    ask patches with [
      pxcor >= x-min and pxcor <= x-max and
      pycor >= y-min and pycor <= y-max and
      (pxcor < (cx - 2) or pxcor > (cx + 2) or pycor < (cy - 2) or pycor > (cy + 2))
    ] [
      if terrain-type = "chinese-farm" [
        set fortified? true
        set pcolor pink
      ]
    ]
  ]
end

to setup-mines
  ask patches with [ terrain-type = "chinese-farm" ] [
    if pycor < 350 and pxcor < 325 [
      if random-float 100 < mine-share [
        set mine? true
        set pcolor red
      ]
    ]
  ]
end


to check-landmines
  ask turtles [
    if [mine?] of patch-here [
      if breed = israeli-tanks [ set israeli-mine-losses israeli-mine-losses + 1 ]
      ;; Turtle touches a mine: remove the mine first, then kill the turtle.
      ;; penalize-death ends in "die", so nothing placed after it would run.
      ;; Remove the mine after triggering and reset the patch color.
      ask patch-here [
        set mine? false
        ;; Restore the patch color based on its terrain.
        if terrain-type = "chinese-farm" [ set pcolor green ]
        if terrain-type = "road" [ set pcolor gray ]
        if terrain-type = "desert-west" [ set pcolor yellow ]
        if is-strategic [ set pcolor violet ]
      ]
      ;; Apply the death penalty and kill the turtle (must stay last).
      penalize-death
    ]
  ]
end
@#$#@#$#@
GRAPHICS-WINDOW
355
10
1387
1043
-1
-1
2.0
1
10
1
1
1
0
1
1
1
0
511
0
511
0
0
1
ticks
30.0

BUTTON
25
98
88
131
NIL
setup
NIL
1
T
OBSERVER
NIL
NIL
NIL
NIL
1

BUTTON
25
145
88
178
NIL
go
T
1
T
OBSERVER
NIL
NIL
NIL
NIL
1

CHOOSER
100
98
320
143
egypt-plan
egypt-plan
"hold" "attack at tick 35" "attack when threatened" "block the roads" "commander" "random commander" "no commander"
1

CHOOSER
25
370
220
415
group-mode
group-mode
"scripts" "learned" "random"
0

SLIDER
25
425
220
458
obedience
obedience
0
100
0.0
5
1
%
HORIZONTAL

SLIDER
25
465
220
498
exploration
exploration
0
1
0.0
0.05
1
NIL
HORIZONTAL

SWITCH
25
505
220
538
learn-commander?
learn-commander?
1
1
-1000

SWITCH
25
545
220
578
learn-groups?
learn-groups?
1
1
-1000

SWITCH
25
585
220
618
unit-learning?
unit-learning?
0
1
-1000

CHOOSER
25
720
220
765
starting-forces
starting-forces
"class" "historical"
0

SLIDER
25
775
220
808
israeli-accuracy
israeli-accuracy
0
100
50.0
0.1
1
%
HORIZONTAL

SLIDER
25
815
220
848
egyptian-accuracy
egyptian-accuracy
0
100
50.0
0.1
1
%
HORIZONTAL

SLIDER
25
855
220
888
mine-share
mine-share
0
10
3.0
0.1
1
%
HORIZONTAL

CHOOSER
25
895
220
940
israel-mode
israel-mode
"class rules" "learned" "random"
0

SLIDER
25
945
220
978
israel-obedience
israel-obedience
0
100
50.0
5
1
%
HORIZONTAL

CHOOSER
25
985
220
1030
learning-side
learning-side
"egyptian" "israeli" "both"
0

SLIDER
25
1040
220
1073
ditch-cover
ditch-cover
0
100
0.0
5
1
%
HORIZONTAL

SLIDER
25
1080
220
1113
commander-turn
commander-turn
5
100
10.0
5
1
ticks
HORIZONTAL

CHOOSER
25
1120
220
1165
learn-from
learn-from
"each order" "whole battle"
0

CHOOSER
25
1170
220
1215
group-goal
group-goal
"orders" "roads"
0

SWITCH
25
1220
220
1253
groups-can-follow?
groups-can-follow?
1
1
-1000

SLIDER
25
1260
220
1293
egypt-learning-speed
egypt-learning-speed
0
5
1.0
0.05
1
x
HORIZONTAL

SLIDER
25
1300
220
1333
israel-learning-speed
israel-learning-speed
0
5
1.0
0.05
1
x
HORIZONTAL

SLIDER
25
1340
220
1373
egypt-openness
egypt-openness
0
5
1.0
0.05
1
x
HORIZONTAL

SLIDER
25
1380
220
1413
israel-openness
israel-openness
0
5
1.0
0.05
1
x
HORIZONTAL

SLIDER
25
1420
220
1453
tank-care
tank-care
0
5
0.0
0.25
1
x
HORIZONTAL

CHOOSER
25
665
220
710
commander-goal
commander-goal
"roads" "farm"
0

SWITCH
25
625
220
658
stop-when-beaten?
stop-when-beaten?
0
1
-1000

PLOT
24
204
224
354
Israeli vs Egyptian
NIL
NIL
0.0
10.0
0.0
10.0
true
false
"" ""
PENS
"Israel" 1.0 0 -15637942 true "" "plot count turtles with [team = \"israeli\"]"
"Egyptian" 1.0 0 -13345367 true "" "plot count turtles with [team = \"egyptian\"]"

@#$#@#$#@
## WHAT IS IT?

(a general understanding of what the model is trying to show or explain)

## HOW IT WORKS

(what rules the agents use to create the overall behavior of the model)

## HOW TO USE IT

(how to use the model, including a description of each of the items in the Interface tab)

## THINGS TO NOTICE

(suggested things for the user to notice while running the model)

## THINGS TO TRY

(suggested things for the user to try to do (move sliders, switches, etc.) with the model)

## EXTENDING THE MODEL

(suggested things to add or change in the Code tab to make the model more complicated, detailed, accurate, etc.)

## NETLOGO FEATURES

(interesting or unusual features of NetLogo that the model uses, particularly in the Code tab; or where workarounds were needed for missing features)

## RELATED MODELS

(models in the NetLogo Models Library and elsewhere which are of related interest)

## CREDITS AND REFERENCES

(a reference to the model's URL on the web if it has one, as well as any other necessary credits, citations, and links)
@#$#@#$#@
default
true
0
Polygon -7500403 true true 150 5 40 250 150 205 260 250

airplane
true
0
Polygon -7500403 true true 150 0 135 15 120 60 120 105 15 165 15 195 120 180 135 240 105 270 120 285 150 270 180 285 210 270 165 240 180 180 285 195 285 165 180 105 180 60 165 15

arrow
true
0
Polygon -7500403 true true 150 0 0 150 105 150 105 293 195 293 195 150 300 150

box
false
0
Polygon -7500403 true true 150 285 285 225 285 75 150 135
Polygon -7500403 true true 150 135 15 75 150 15 285 75
Polygon -7500403 true true 15 75 15 225 150 285 150 135
Line -16777216 false 150 285 150 135
Line -16777216 false 150 135 15 75
Line -16777216 false 150 135 285 75

bug
true
0
Circle -7500403 true true 96 182 108
Circle -7500403 true true 110 127 80
Circle -7500403 true true 110 75 80
Line -7500403 true 150 100 80 30
Line -7500403 true 150 100 220 30

butterfly
true
0
Polygon -7500403 true true 150 165 209 199 225 225 225 255 195 270 165 255 150 240
Polygon -7500403 true true 150 165 89 198 75 225 75 255 105 270 135 255 150 240
Polygon -7500403 true true 139 148 100 105 55 90 25 90 10 105 10 135 25 180 40 195 85 194 139 163
Polygon -7500403 true true 162 150 200 105 245 90 275 90 290 105 290 135 275 180 260 195 215 195 162 165
Polygon -16777216 true false 150 255 135 225 120 150 135 120 150 105 165 120 180 150 165 225
Circle -16777216 true false 135 90 30
Line -16777216 false 150 105 195 60
Line -16777216 false 150 105 105 60

car
false
0
Polygon -7500403 true true 300 180 279 164 261 144 240 135 226 132 213 106 203 84 185 63 159 50 135 50 75 60 0 150 0 165 0 225 300 225 300 180
Circle -16777216 true false 180 180 90
Circle -16777216 true false 30 180 90
Polygon -16777216 true false 162 80 132 78 134 135 209 135 194 105 189 96 180 89
Circle -7500403 true true 47 195 58
Circle -7500403 true true 195 195 58

circle
false
0
Circle -7500403 true true 0 0 300

circle 2
false
0
Circle -7500403 true true 0 0 300
Circle -16777216 true false 30 30 240

cow
false
0
Polygon -7500403 true true 200 193 197 249 179 249 177 196 166 187 140 189 93 191 78 179 72 211 49 209 48 181 37 149 25 120 25 89 45 72 103 84 179 75 198 76 252 64 272 81 293 103 285 121 255 121 242 118 224 167
Polygon -7500403 true true 73 210 86 251 62 249 48 208
Polygon -7500403 true true 25 114 16 195 9 204 23 213 25 200 39 123

cylinder
false
0
Circle -7500403 true true 0 0 300

dot
false
0
Circle -7500403 true true 90 90 120

face happy
false
0
Circle -7500403 true true 8 8 285
Circle -16777216 true false 60 75 60
Circle -16777216 true false 180 75 60
Polygon -16777216 true false 150 255 90 239 62 213 47 191 67 179 90 203 109 218 150 225 192 218 210 203 227 181 251 194 236 217 212 240

face neutral
false
0
Circle -7500403 true true 8 7 285
Circle -16777216 true false 60 75 60
Circle -16777216 true false 180 75 60
Rectangle -16777216 true false 60 195 240 225

face sad
false
0
Circle -7500403 true true 8 8 285
Circle -16777216 true false 60 75 60
Circle -16777216 true false 180 75 60
Polygon -16777216 true false 150 168 90 184 62 210 47 232 67 244 90 220 109 205 150 198 192 205 210 220 227 242 251 229 236 206 212 183

fish
false
0
Polygon -1 true false 44 131 21 87 15 86 0 120 15 150 0 180 13 214 20 212 45 166
Polygon -1 true false 135 195 119 235 95 218 76 210 46 204 60 165
Polygon -1 true false 75 45 83 77 71 103 86 114 166 78 135 60
Polygon -7500403 true true 30 136 151 77 226 81 280 119 292 146 292 160 287 170 270 195 195 210 151 212 30 166
Circle -16777216 true false 215 106 30

flag
false
0
Rectangle -7500403 true true 60 15 75 300
Polygon -7500403 true true 90 150 270 90 90 30
Line -7500403 true 75 135 90 135
Line -7500403 true 75 45 90 45

flower
false
0
Polygon -10899396 true false 135 120 165 165 180 210 180 240 150 300 165 300 195 240 195 195 165 135
Circle -7500403 true true 85 132 38
Circle -7500403 true true 130 147 38
Circle -7500403 true true 192 85 38
Circle -7500403 true true 85 40 38
Circle -7500403 true true 177 40 38
Circle -7500403 true true 177 132 38
Circle -7500403 true true 70 85 38
Circle -7500403 true true 130 25 38
Circle -7500403 true true 96 51 108
Circle -16777216 true false 113 68 74
Polygon -10899396 true false 189 233 219 188 249 173 279 188 234 218
Polygon -10899396 true false 180 255 150 210 105 210 75 240 135 240

house
false
0
Rectangle -7500403 true true 45 120 255 285
Rectangle -16777216 true false 120 210 180 285
Polygon -7500403 true true 15 120 150 15 285 120
Line -16777216 false 30 120 270 120

leaf
false
0
Polygon -7500403 true true 150 210 135 195 120 210 60 210 30 195 60 180 60 165 15 135 30 120 15 105 40 104 45 90 60 90 90 105 105 120 120 120 105 60 120 60 135 30 150 15 165 30 180 60 195 60 180 120 195 120 210 105 240 90 255 90 263 104 285 105 270 120 285 135 240 165 240 180 270 195 240 210 180 210 165 195
Polygon -7500403 true true 135 195 135 240 120 255 105 255 105 285 135 285 165 240 165 195

line
true
0
Line -7500403 true 150 0 150 300

line half
true
0
Line -7500403 true 150 0 150 150

pentagon
false
0
Polygon -7500403 true true 150 15 15 120 60 285 240 285 285 120

person
false
0
Circle -7500403 true true 110 5 80
Polygon -7500403 true true 105 90 120 195 90 285 105 300 135 300 150 225 165 300 195 300 210 285 180 195 195 90
Rectangle -7500403 true true 127 79 172 94
Polygon -7500403 true true 195 90 240 150 225 180 165 105
Polygon -7500403 true true 105 90 60 150 75 180 135 105

plant
false
0
Rectangle -7500403 true true 135 90 165 300
Polygon -7500403 true true 135 255 90 210 45 195 75 255 135 285
Polygon -7500403 true true 165 255 210 210 255 195 225 255 165 285
Polygon -7500403 true true 135 180 90 135 45 120 75 180 135 210
Polygon -7500403 true true 165 180 165 210 225 180 255 120 210 135
Polygon -7500403 true true 135 105 90 60 45 45 75 105 135 135
Polygon -7500403 true true 165 105 165 135 225 105 255 45 210 60
Polygon -7500403 true true 135 90 120 45 150 15 180 45 165 90

sheep
false
15
Circle -1 true true 203 65 88
Circle -1 true true 70 65 162
Circle -1 true true 150 105 120
Polygon -7500403 true false 218 120 240 165 255 165 278 120
Circle -7500403 true false 214 72 67
Rectangle -1 true true 164 223 179 298
Polygon -1 true true 45 285 30 285 30 240 15 195 45 210
Circle -1 true true 3 83 150
Rectangle -1 true true 65 221 80 296
Polygon -1 true true 195 285 210 285 210 240 240 210 195 210
Polygon -7500403 true false 276 85 285 105 302 99 294 83
Polygon -7500403 true false 219 85 210 105 193 99 201 83

square
false
0
Rectangle -7500403 true true 30 30 270 270

square 2
false
0
Rectangle -7500403 true true 30 30 270 270
Rectangle -16777216 true false 60 60 240 240

star
false
0
Polygon -7500403 true true 151 1 185 108 298 108 207 175 242 282 151 216 59 282 94 175 3 108 116 108

target
false
0
Circle -7500403 true true 0 0 300
Circle -16777216 true false 30 30 240
Circle -7500403 true true 60 60 180
Circle -16777216 true false 90 90 120
Circle -7500403 true true 120 120 60

tree
false
0
Circle -7500403 true true 118 3 94
Rectangle -6459832 true false 120 195 180 300
Circle -7500403 true true 65 21 108
Circle -7500403 true true 116 41 127
Circle -7500403 true true 45 90 120
Circle -7500403 true true 104 74 152

triangle
false
0
Polygon -7500403 true true 150 30 15 255 285 255

triangle 2
false
0
Polygon -7500403 true true 150 30 15 255 285 255
Polygon -16777216 true false 151 99 225 223 75 224

truck
false
0
Rectangle -7500403 true true 4 45 195 187
Polygon -7500403 true true 296 193 296 150 259 134 244 104 208 104 207 194
Rectangle -1 true false 195 60 195 105
Polygon -16777216 true false 238 112 252 141 219 141 218 112
Circle -16777216 true false 234 174 42
Rectangle -7500403 true true 181 185 214 194
Circle -16777216 true false 144 174 42
Circle -16777216 true false 24 174 42
Circle -7500403 false true 24 174 42
Circle -7500403 false true 144 174 42
Circle -7500403 false true 234 174 42

turtle
true
0
Polygon -10899396 true false 215 204 240 233 246 254 228 266 215 252 193 210
Polygon -10899396 true false 195 90 225 75 245 75 260 89 269 108 261 124 240 105 225 105 210 105
Polygon -10899396 true false 105 90 75 75 55 75 40 89 31 108 39 124 60 105 75 105 90 105
Polygon -10899396 true false 132 85 134 64 107 51 108 17 150 2 192 18 192 52 169 65 172 87
Polygon -10899396 true false 85 204 60 233 54 254 72 266 85 252 107 210
Polygon -7500403 true true 119 75 179 75 209 101 224 135 220 225 175 261 128 261 81 224 74 135 88 99

wheel
false
0
Circle -7500403 true true 3 3 294
Circle -16777216 true false 30 30 240
Line -7500403 true 150 285 150 15
Line -7500403 true 15 150 285 150
Circle -7500403 true true 120 120 60
Line -7500403 true 216 40 79 269
Line -7500403 true 40 84 269 221
Line -7500403 true 40 216 269 79
Line -7500403 true 84 40 221 269

wolf
false
0
Polygon -16777216 true false 253 133 245 131 245 133
Polygon -7500403 true true 2 194 13 197 30 191 38 193 38 205 20 226 20 257 27 265 38 266 40 260 31 253 31 230 60 206 68 198 75 209 66 228 65 243 82 261 84 268 100 267 103 261 77 239 79 231 100 207 98 196 119 201 143 202 160 195 166 210 172 213 173 238 167 251 160 248 154 265 169 264 178 247 186 240 198 260 200 271 217 271 219 262 207 258 195 230 192 198 210 184 227 164 242 144 259 145 284 151 277 141 293 140 299 134 297 127 273 119 270 105
Polygon -7500403 true true -1 195 14 180 36 166 40 153 53 140 82 131 134 133 159 126 188 115 227 108 236 102 238 98 268 86 269 92 281 87 269 103 269 113

x
false
0
Polygon -7500403 true true 270 75 225 30 30 225 75 270
Polygon -7500403 true true 30 75 75 30 270 225 225 270
@#$#@#$#@
NetLogo 6.4.0
@#$#@#$#@
@#$#@#$#@
@#$#@#$#@
<experiments>
  <experiment name="gridSearch" repetitions="30" runMetricsEveryStep="true">
    <setup>setup</setup>
    <go>go</go>
    <timeLimit steps="200"/>
    <metric>count israeli-tanks</metric>
    <metric>count egyptian-tanks</metric>
    <metric>count infantry with [team = "israeli"]</metric>
    <metric>count infantry with [team = "egyptian"]</metric>
    <metric>count bridgehead-zone with [captured-by = "israeli"]</metric>
    <metric>count bridgehead-zone with [captured-by = "egyptian"]</metric>
    <metric>count chinese-farm-patches with [captured-by = "israeli"]</metric>
    <metric>count chinese-farm-patches with [captured-by = "egyptian"]</metric>
    <enumeratedValueSet variable="e-epsilon">
      <value value="0.1"/>
      <value value="0.5"/>
      <value value="0.9"/>
    </enumeratedValueSet>
    <enumeratedValueSet variable="e-alpha">
      <value value="0.1"/>
      <value value="0.5"/>
      <value value="0.9"/>
    </enumeratedValueSet>
    <enumeratedValueSet variable="e-gamma">
      <value value="0.1"/>
      <value value="0.5"/>
      <value value="0.9"/>
    </enumeratedValueSet>
  </experiment>
  <experiment name="gridSearch (1)" repetitions="30" runMetricsEveryStep="true">
    <setup>setup</setup>
    <go>go</go>
    <timeLimit steps="200"/>
    <metric>count israeli-tanks</metric>
    <metric>count egyptian-tanks</metric>
    <metric>count infantry with [team = "israeli"]</metric>
    <metric>count infantry with [team = "egyptian"]</metric>
    <metric>count bridgehead-zone with [captured-by = "israeli"]</metric>
    <metric>count bridgehead-zone with [captured-by = "egyptian"]</metric>
    <metric>count chinese-farm-patches with [captured-by = "israeli"]</metric>
    <metric>count chinese-farm-patches with [captured-by = "egyptian"]</metric>
    <enumeratedValueSet variable="e-epsilon">
      <value value="0.1"/>
    </enumeratedValueSet>
    <enumeratedValueSet variable="e-alpha">
      <value value="0.1"/>
      <value value="0.5"/>
      <value value="0.9"/>
    </enumeratedValueSet>
    <enumeratedValueSet variable="e-gamma">
      <value value="0.1"/>
      <value value="0.5"/>
      <value value="0.9"/>
    </enumeratedValueSet>
  </experiment>
</experiments>
@#$#@#$#@
@#$#@#$#@
default
0.0
-0.2 0 0.0 1.0
0.0 1 1.0 0.0
0.2 0 0.0 1.0
link direction
true
0
Line -7500403 true 150 150 90 180
Line -7500403 true 150 150 210 180
@#$#@#$#@
0
@#$#@#$#@
