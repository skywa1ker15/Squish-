extends Node
## Bakes the procedural FX sprite atlas (assets/shaders/fx_atlas.gdshader) once on the GPU: renders a
## 1024x512 SubViewport a single time, reads it back, builds mipmaps and keeps the ImageTexture in a
## static var. Every FX system draws all its sprites from this one texture so each canvas item batches
## into a single draw call. Until the bake finishes (2 frames) `texture` is null and FX skip drawing.

const SHADER := preload("res://assets/shaders/fx_atlas.gdshader")
const SIZE := Vector2i(1024, 512)
const CELL := 64

## Small 64 px cells (left half, 8 x 8 grid). Ids must match fx_atlas.gdshader.
enum { GLOW, DISC, SOFT, STAR, SPARKLE, HEART, SQUARE, CAPSULE, BUBBLE, LEAF, FISH, BIRD, BUTTERFLY, SHARD,
	CLOUD, SNOWFLAKE, STREAK, TAIL, SOFT_RING, CHUNK, DIAMOND, SMOKE, WEDGE, DROP, COIN, FLARE, SHIELD, RAY,
	CRESCENT }
## Ring variants (right half, 256 px): thickness / centre radius in sprite units.
const RING_T := [0.05, 0.10, 0.18, 0.32]

static var texture: Texture2D = null
static var _baker: Node = null
static var _regions: Array = []
static var _ring_regions: Array = []

var _sv: SubViewport
var _frames := 0


## Starts the bake (idempotent). Call from any node's _ready / _enter_tree.
static func ensure(tree: SceneTree) -> void:
	if texture != null or _baker != null or tree == null:
		return
	if DisplayServer.get_name() == "headless":
		# no GPU: a tiny placeholder keeps the draw code paths alive in headless tests
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		texture = ImageTexture.create_from_image(img)
		return
	var b: Node = load("res://scripts/fx/atlas_baker.gd").new()
	b.name = "FxAtlasBaker"
	_baker = b
	tree.root.add_child.call_deferred(b)


## Atlas source rect of a small cell, inset by half a texel.
static func region(id: int) -> Rect2:
	if _regions.is_empty():
		for i in 64:
			_regions.append(Rect2(float((i % 8) * CELL), float((i / 8) * CELL), CELL, CELL))
	return _regions[id]


static func ring_region(k: int) -> Rect2:
	if _ring_regions.is_empty():
		for i in 4:
			_ring_regions.append(Rect2(512.0 + float((i % 2) * 256), float((i / 2) * 256), 256.0, 256.0))
	return _ring_regions[k]


## Content of the small cells covers [-1/1.08, 1/1.08] of the half cell (padding): draw rects this much
## bigger than the visual radius.
const PAD := 1.08


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_sv = SubViewport.new()
	_sv.size = SIZE
	_sv.transparent_bg = true
	_sv.disable_3d = true
	_sv.gui_disable_input = true
	_sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cr := ColorRect.new()
	cr.size = Vector2(SIZE)
	cr.color = Color.WHITE
	var m := ShaderMaterial.new()
	m.shader = SHADER
	cr.material = m
	_sv.add_child(cr)
	add_child(_sv)


func _process(_delta: float) -> void:
	_frames += 1
	if _frames < 3:
		return
	var img := _sv.get_texture().get_image()
	if img == null or img.is_empty():
		if _frames > 30:
			_baker = null
			queue_free()
		return
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	texture = ImageTexture.create_from_image(img)
	set_process(false)
	queue_free()
