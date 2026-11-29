class_name Session
extends Node
## Run-wide state: wallet, chaos score and heat (how hard the city is
## looking for you). Find it with Session.of(node).

signal changed
signal message(text: String)

const MAX_HEAT := 5.0
## Seconds after the last noisy hack before heat starts cooling.
const COOL_DELAY := 5.0
const COOL_RATE := 0.25

var money := 0
var chaos := 0
var heat := 0.0
var _quiet_for := 0.0


static func of(node: Node) -> Session:
	return node.get_tree().get_first_node_in_group("session") as Session


func _enter_tree() -> void:
	add_to_group("session")


func add_money(amount: int, why := "") -> void:
	money += amount
	if why != "":
		message.emit("+£%d  %s" % [amount, why])
	changed.emit()


func add_chaos(amount: int) -> void:
	chaos += amount
	changed.emit()


func add_heat(amount: float) -> void:
	if amount <= 0.0:
		return
	heat = clampf(heat + amount, 0.0, MAX_HEAT)
	_quiet_for = 0.0
	changed.emit()


## Whole "wanted stars", 0-5.
func stars() -> int:
	return int(floor(heat))


func say(text: String) -> void:
	message.emit(text)


func _process(delta: float) -> void:
	if heat <= 0.0:
		return
	_quiet_for += delta
	if _quiet_for > COOL_DELAY:
		heat = maxf(0.0, heat - COOL_RATE * delta)
		changed.emit()
