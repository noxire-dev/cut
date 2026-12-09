class_name Encounter
extends RefCounted
## One meeting on the road, as a story: you walk up with your sword sheathed, a
## man speaks, and it ends in talk, a duel, and a choice over a beaten man. It
## decides nothing about who gets cut; it reads the fight and remembers what you did.

enum Phase { WALK, TALK, DUEL, YIELDED, END }
enum Outcome { NONE, SPARED, EXECUTED, KILLED, DIED }

const NEAR := 3.2 ## metres at which he speaks
## [who, what]. The last line is his call to fight.
const LINES: Array[Array] = [
	["HE", "You walk like him. Slower now."],
	["HE", "Ishibe ford, nineteen winters ago. You cut down a ferryman for his boat."],
	["YOU", "I remember the boat."],
	["HE", "He was my father. I have practised for you every day since."],
	["HE", "Draw."],
]

var phase := Phase.WALK
var outcome := Outcome.NONE
var line := -1 ## index into LINES of what is being said, -1 for silence
var heard := false ## you let him finish before the swords came out
var sheathed := true ## whether your sword is in its scabbard
var hostile := false ## whether he fights


## Advance by one tick. `talk` and `draw` are this tick's key presses: `talk` hears
## the next line, `draw` takes the sword out, or puts it away over a man who has yielded.
func step(w: Sim, talk: bool, draw: bool) -> void:
	var me := w.a
	var him := w.b
	match phase:
		Phase.WALK, Phase.TALK:
			if phase == Phase.WALK and me.pos.distance_to(him.pos) < NEAR:
				phase = Phase.TALK
				line = 0
			elif phase == Phase.TALK and talk:
				line += 1
				heard = line == LINES.size() - 1
			if draw or heard: # you chose the sword, or he has said everything he came to say
				phase = Phase.DUEL
				sheathed = false
				hostile = true
				if not heard:
					line = -1
		Phase.DUEL:
			if not me.alive:
				_end(Outcome.DIED)
			elif not him.alive:
				_end(Outcome.KILLED)
			elif him.yielded:
				phase = Phase.YIELDED
				line = -1
		Phase.YIELDED:
			if not him.alive:
				_end(Outcome.EXECUTED)
			elif draw:
				sheathed = true
				_end(Outcome.SPARED)


func _end(how: Outcome) -> void:
	phase = Phase.END
	outcome = how
	line = -1


## Who is speaking and what they say, or two empty strings.
func speech() -> Array[String]:
	if line < 0:
		return ["", ""]
	return [LINES[line][0], LINES[line][1]]


## What the moment asks of the player.
func prompt() -> String:
	match phase:
		Phase.WALK:
			return "W  walk to him          F  draw your sword"
		Phase.TALK:
			return "E  hear him out          F  draw your sword"
		Phase.YIELDED:
			return "HE HAS YIELDED  ·  F  sheathe your sword and leave him  ·  or cut"
		Phase.END:
			return "R  walk in again"
	return ""


## The card that closes the scene: [kanji, headline, what it meant].
func ending() -> Array[String]:
	var why := "The ferryman's son." if heard else "You never learned why he came."
	match outcome:
		Outcome.SPARED:
			return ["生", "YOU LET HIM LIVE", "He knows your face now, and you know his." if heard else why]
		Outcome.EXECUTED:
			return ["業", "YOU CUT DOWN A BEATEN MAN", "Nineteen winters, and nothing has changed." if heard else why]
		Outcome.KILLED:
			return ["斬", "HE DIED ON HIS FEET", "The ferryman's son. You carry both of them now." if heard else why]
		Outcome.DIED:
			return ["敗", "THE FERRYMAN'S SON GOES HOME" if heard else "YOU WERE CUT DOWN", "" if heard else why]
	return ["", "", ""]
