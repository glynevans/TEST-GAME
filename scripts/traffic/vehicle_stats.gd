class_name VehicleStats
extends RefCounted
## Handling numbers per vehicle type (Stage 3E). Speeds in m/s
## (24 m/s is about 54 mph). grip / drift_grip: how fast sideways sliding
## dies away (higher = grippier). steer_rate: radians per second at speed.

const TYPES := {
	"car":  {"top_speed": 24.0, "reverse_speed": 8.0, "accel": 13.0, "brake": 26.0, "boost": 1.35,
		"steer_rate": 2.3, "grip": 7.0, "drift_grip": 1.2, "mass": 1.0, "cam_zoom": 40.0},
	"cab":  {"top_speed": 22.0, "reverse_speed": 7.0, "accel": 11.0, "brake": 24.0, "boost": 1.3,
		"steer_rate": 2.6, "grip": 8.0, "drift_grip": 1.4, "mass": 1.1, "cam_zoom": 40.0},
	"van":  {"top_speed": 20.0, "reverse_speed": 6.0, "accel": 9.0, "brake": 20.0, "boost": 1.25,
		"steer_rate": 1.9, "grip": 6.0, "drift_grip": 1.5, "mass": 1.6, "cam_zoom": 44.0},
	"bus":  {"top_speed": 15.0, "reverse_speed": 5.0, "accel": 5.5, "brake": 14.0, "boost": 1.15,
		"steer_rate": 1.2, "grip": 5.0, "drift_grip": 2.0, "mass": 3.5, "cam_zoom": 52.0},
	"bike": {"top_speed": 28.0, "reverse_speed": 4.0, "accel": 17.0, "brake": 30.0, "boost": 1.4,
		"steer_rate": 3.0, "grip": 9.0, "drift_grip": 1.0, "mass": 0.5, "cam_zoom": 38.0},
}


static func of(type: String) -> Dictionary:
	return TYPES.get(type, TYPES.car)
