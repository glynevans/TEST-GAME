extends Node3D
## Cash machine set into a shopfront. Two ways to rob it:
##   Skim cards   quiet: a trickle of money, barely any heat
##   Jackpot      loud: sprays notes into the street, alarm, lots of heat

const PickupScript := preload("res://scripts/devices/cash_pickup.gd")
const SCREEN := Vector3(0.5, 0.35, 0.05)

var cash_left := 200
var _skim_left := 0.0
var _skim_tick := 0.0
var _alarm_left := 0.0
var _screen: MeshInstance3D
var _alert: Label3D


func _ready() -> void:
	add_to_group("atms")
	var b := StyleKit.Builder.new()
	b.box(Transform3D(Basis(), Vector3(0, 1.3, 0)), Vector3(0.9, 1.4, 0.3), Color("cfd8dc"))
	b.box(Transform3D(Basis(), Vector3(0, 2.1, 0)), Vector3(0.9, 0.25, 0.32), Color("0ead69"))
	b.flush_to(self, "Body")
	_screen = StyleKit.box(SCREEN, Color("4cc9f0"), 0.6)
	_screen.position = Vector3(0, 1.55, -0.17)
	add_child(_screen)
	var dmg := Damageable.new()
	dmg.max_hp = 40.0
	dmg.radius = 0.7
	dmg.position = Vector3(0, 1.3, 0)
	dmg.immune.assign(["taser", "melee"])
	dmg.handler = self
	add_child(dmg)

	var hackable := Hackable.new()
	hackable.display_name = "Cash machine"
	hackable.cooldown = 1.5
	hackable.handler = self
	hackable.position = Vector3(0, 1.6, -0.3)
	add_child(hackable)


func can_hack() -> bool:
	return cash_left > 0 and _skim_left <= 0.0


func hack_actions() -> Array:
	return [
		Hackable.action("skim", "Skim cards (quiet)", 0.2, 0),
		Hackable.action("jackpot", "Jackpot (loud)", 1.5, 10),
	]


func on_hack(id: String) -> String:
	if id == "skim":
		_skim_left = 8.0
		_skim_tick = 0.0
		return "Skimming card data..."
	# Jackpot: spray up to 8 notes, worth £20 each.
	var notes := mini(8, cash_left / 20)
	cash_left -= notes * 20
	var out := global_basis * Vector3(0, 0, -1)
	for i in notes:
		var p := PickupScript.new()
		p.value = 20
		get_parent().add_child(p)
		p.global_position = global_position + Vector3.UP * 1.4 + out * 0.4
		p.velocity = out * randf_range(2.0, 5.0) + Vector3(randf_range(-2, 2), randf_range(4, 7), randf_range(-2, 2))
	_alarm_left = 6.0
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		ped.panic_from(global_position, 14.0)
	return "JACKPOT! cash everywhere"


## Shot open: whatever's left sprays out, and the alarm goes.
func on_destroyed(_kind: String, _from: Vector3) -> void:
	if cash_left > 0:
		on_hack("jackpot")
	Fx.sparks(self, Vector3(0, 1.4, -0.2))


func _process(delta: float) -> void:
	if _skim_left > 0.0:
		_skim_left -= delta
		_skim_tick -= delta
		if _skim_tick <= 0.0 and cash_left > 0:
			_skim_tick = 2.0
			var amount := mini(15, cash_left)
			cash_left -= amount
			var session := Session.of(self)
			if session:
				session.add_money(amount, "card skim")
	if _alarm_left > 0.0:
		_alarm_left -= delta
		if _alert == null:
			_alert = Fx.alert_label("ALARM", StyleKit.color("heat"))
			_alert.position = Vector3(0, 3.0, 0)
			add_child(_alert)
		var flash := fmod(_alarm_left, 0.5) < 0.25
		_alert.visible = flash
		StyleKit.recolor(_screen, SCREEN, StyleKit.color("heat") if flash else Color("4cc9f0"), 1.0)
		if _alarm_left <= 0.0:
			_alert.visible = false
			StyleKit.recolor(_screen, SCREEN, Color("555566") if cash_left <= 0 else Color("4cc9f0"), 0.3)
