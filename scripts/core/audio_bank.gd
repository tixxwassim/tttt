class_name AudioBank
extends RefCounted
## Loads the generated WAV files and plays one-shot sounds.

static func get_stream(sound: String, loop: bool = false) -> AudioStream:
	var path := "res://assets/audio/%s.wav" % sound
	if not ResourceLoader.exists(path):
		return null
	var s: AudioStreamWAV = load(path) as AudioStreamWAV
	if s != null and loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(s.get_length() * float(s.mix_rate))
	return s


static func play_3d(ctx: Node, sound: String, pos: Vector3, db: float = 0.0, pitch: float = 1.0) -> void:
	var s := get_stream(sound)
	if s == null or ctx == null or not ctx.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = db
	p.pitch_scale = pitch
	p.max_distance = 70.0
	p.unit_size = 6.0
	ctx.get_tree().current_scene.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


static func play_2d(ctx: Node, sound: String, db: float = 0.0, pitch: float = 1.0) -> void:
	var s := get_stream(sound)
	if s == null or ctx == null or not ctx.is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = db
	p.pitch_scale = pitch
	ctx.get_tree().current_scene.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
