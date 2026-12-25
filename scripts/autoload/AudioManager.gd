extends Node
## 全域音效與氛圍配樂管理器（Autoload: AudioManager）

const SFX_LIST := [
	"place", "rotate", "snip", "void_chime", "crack",
	"kintsugi", "shatter", "score_tick", "seal_stamp",
	"buy", "win", "lose"
]

var sfx_streams: Dictionary = {}
var sfx_pool: Array[AudioStreamPlayer] = []
var bgm_player: AudioStreamPlayer
var pool_idx: int = 0
var muted: bool = false

func _ready() -> void:
	for sfx_name in SFX_LIST:
		var path := "res://assets/audio/sfx/%s.wav" % sfx_name
		var stream := _load_audio(path)
		if stream != null:
			sfx_streams[sfx_name] = stream

	for i in range(8):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		sfx_pool.append(p)

	bgm_player = AudioStreamPlayer.new()
	bgm_player.bus = "Master"
	bgm_player.volume_db = -12.0
	add_child(bgm_player)
	var bgm_stream := _load_audio("res://assets/audio/bgm/atelier_loop.wav")
	if bgm_stream != null:
		bgm_player.stream = bgm_stream
		bgm_player.finished.connect(_on_bgm_finished)
		if not DisplayServer.get_name().to_lower().contains("headless"):
			bgm_player.play()

func _load_audio(res_path: String) -> AudioStream:
	if ResourceLoader.exists(res_path):
		return ResourceLoader.load(res_path) as AudioStream
	return null

func _on_bgm_finished() -> void:
	if not muted and bgm_player.stream != null:
		bgm_player.play()

func set_muted(value: bool) -> void:
	muted = value
	if muted:
		if bgm_player.playing:
			bgm_player.stop()
	else:
		ensure_bgm_playing()

func ensure_bgm_playing() -> void:
	if muted or bgm_player == null or bgm_player.stream == null:
		return
	if not bgm_player.playing and not DisplayServer.get_name().to_lower().contains("headless"):
		bgm_player.play()

func play_sfx(sfx_name: String, pitch_scale: float = 1.0, volume_db: float = -3.0) -> void:
	if muted:
		return
	if not sfx_streams.has(sfx_name):
		return
	var p: AudioStreamPlayer = sfx_pool[pool_idx]
	pool_idx = (pool_idx + 1) % sfx_pool.size()
	p.stop()
	p.stream = sfx_streams[sfx_name]
	p.pitch_scale = clampf(pitch_scale, 0.5, 2.5)
	p.volume_db = volume_db
	p.play()
