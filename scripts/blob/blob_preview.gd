class_name BlobPreview
extends Control
## STUB (owner: blob agent). Live, wobbling blob for menus / collection cards.
## mode "idle": blob sits centred, breathes, hops occasionally, jiggles when tapped.
## mode "orbit": small blob loops around the rect showing its trail (trail previews).

var skin_id := "classic"
var eye_id := "classic"
var trail_id := ""
var mode := "idle"
var blob_scale := 1.0      ## 1.0 = radius fits ~38% of min(rect width, height)
var interactive := true


func configure(p_skin: String, p_eyes: String, p_trail: String = "", p_mode: String = "idle") -> void:
	skin_id = p_skin
	eye_id = p_eyes
	trail_id = p_trail
	mode = p_mode


func jiggle(_strength: float = 1.0) -> void:
	pass
