extends Node3D
## A hackable appliance inside a building. Only exists while the scanner
## shows that building's interior, so it can only be hacked while scanning.
## 3b gives each kind a first set of hacks; 3c extends the catalogue
## (wiring, safes, alarm panels).

## kind -> [display name, [action id, label, heat, chaos], ...]
const KINDS := {
	"pc": ["Computer", ["files", "Copy files", 0.1, 0], ["ransom", "Ransomware", 0.5, 10]],
	"tv": ["Smart TV", ["channel", "Change channel", 0.0, 2], ["blast", "Max volume", 0.3, 8]],
	"speaker": ["Smart speaker", ["blast", "Max volume", 0.3, 8]],
	"router": ["Wi-Fi router", ["piggyback", "Piggyback (+scan range)", 0.1, 0]],
	"fridge": ["Smart fridge", ["defrost", "Defrost", 0.0, 1]],
	"till": ["Till", ["drain", "Drain the till", 0.6, 5]],
	"decks": ["DJ decks", ["blast", "Drop the bass", 0.3, 8]],
	"jukebox": ["Jukebox", ["blast", "Play it LOUD", 0.3, 8]],
	"amp": ["Amp", ["blast", "Feedback blast", 0.4, 10]],
	"fruit_machine": ["Fruit machine", ["payout", "Pay out", 1.0, 5]],
	"coffee": ["Coffee machine", ["overload", "Overload", 0.3, 10]],
	"grill": ["Grill", ["overload", "Overload", 0.4, 12]],
	"fryer": ["Fryer", ["overload", "Overload", 0.4, 12]],
	"server": ["Server rack", ["intel", "Steal intel", 0.8, 0], ["crash", "Crash it", 0.5, 10]],
	"mining_rig": ["Mining rig", ["crypto", "Drain the wallet", 0.8, 0], ["overload", "Overclock", 0.4, 12]],
	"printer": ["Printer", ["print", "Print ransom notes", 0.1, 3]],
	"arcade": ["Arcade cabinet", ["free", "Free play", 0.0, 2]],
}

var kind := "pc"
var used := {}       # action id -> true, for one-shot hacks


func _ready() -> void:
	var h := Hackable.new()
	h.display_name = KINDS[kind][0]
	h.cooldown = 1.0
	h.handler = self
	add_child(h)


func hack_actions() -> Array:
	var out := []
	for i in range(1, KINDS[kind].size()):
		var a: Array = KINDS[kind][i]
		if not used.has(a[0]):
			out.append(Hackable.action(a[0], a[1], a[2], a[3]))
	return out


func can_hack() -> bool:
	return not hack_actions().is_empty()


func on_hack(id: String) -> String:
	var session := Session.of(self)
	var name_text: String = KINDS[kind][0]
	match id:
		"files":
			used[id] = true
			_pay(session, randi_range(10, 40), "files sold")
			return "%s: files copied" % name_text
		"ransom":
			used[id] = true
			return "%s: RANSOMWARE screen up" % name_text
		"channel":
			return "%s: channel changed" % name_text
		"blast":
			_scare(14.0)
			return "%s: deafening!" % name_text
		"piggyback":
			used[id] = true
			if session:
				session.scan_bonus += 5.0
			return "Router hijacked: scan range +5 m"
		"defrost":
			used[id] = true
			return "Fridge defrosted. Petty, but satisfying."
		"drain":
			used[id] = true
			_pay(session, randi_range(20, 80), "till")
			return "%s drained" % name_text
		"payout":
			used[id] = true
			_pay(session, randi_range(50, 150), "fruit machine")
			_scare(8.0)
			return "Fruit machine JACKPOT"
		"overload", "crash":
			used["overload"] = true
			used["crash"] = true
			Fx.sparks(self, Vector3.ZERO)
			_scare(10.0)
			return "%s overloaded" % name_text
		"intel":
			used[id] = true
			_pay(session, randi_range(60, 160), "intel sold")
			return "Server intel stolen"
		"crypto":
			used[id] = true
			_pay(session, randi_range(80, 200), "crypto wallet")
			return "Crypto wallet drained"
		"print":
			used[id] = true
			return "Printer is spewing ransom notes"
		"free":
			return "Arcade on free play"
	return "%s hacked" % name_text


func _pay(session: Session, amount: int, why: String) -> void:
	if session:
		session.add_money(amount, why)


func _scare(radius: float) -> void:
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		ped.panic_from(global_position, radius)
