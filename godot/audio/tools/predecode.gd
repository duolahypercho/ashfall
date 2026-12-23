extends SceneTree
## Offline. Rebuild the resident combat effects from the original bank.
## Run with Godot --headless --path . --script audio/tools/predecode.gd
const BANK := "res://audio/bank/"
const OUTPUT := "res://audio/cues/impacts.res"

func _init() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BANK + "manifest.json"))
	var samples := {}
	var bytes := 0
	var tmp := ProjectSettings.globalize_path("user://ashfall-%d.wav" % OS.get_process_id())
	for sound: Dictionary in manifest.sounds.values():
		if sound.loop: continue
		for file: String in sound.files:
			if not file.ends_with(".ogg") or samples.has(file): continue
			var src := ProjectSettings.globalize_path(BANK + file)
			var args := PackedStringArray(["-nostdin", "-v", "error", "-n", "-i", src, "-c:a", "pcm_s16le", tmp])
			var log := []
			var result := OS.execute("ffmpeg", args, log, true)
			if result != 0:
				push_error("Decode failed for %s (%d) %s" % [file, result, log])
				quit(1)
				return
			var sample := AudioStreamWAV.load_from_file(tmp, {"compress/mode": 0})
			DirAccess.remove_absolute(tmp)
			if not sample or sample.get_length() <= 0 or sample.format != AudioStreamWAV.FORMAT_16_BITS:
				push_error("Invalid sample " + file)
				quit(1)
				return
			# Vorbis packets can include padding past the final sample.
			var source := AudioStreamOggVorbis.load_from_file(src)
			var length := roundi(source.get_length() * sample.mix_rate) * (4 if sample.stereo else 2)
			var pcm := sample.data
			if length != pcm.size():
				pcm.resize(length)
				sample.data = pcm
			bytes += length
			samples[file] = [FileAccess.get_sha256(src), sample]
	var bank := Resource.new()
	bank.set_meta("samples", samples)
	var err := ResourceSaver.save(bank, OUTPUT)
	print("Decoded %d effects, %.2f MiB of PCM. Save result %s" % [samples.size(), bytes / 1048576.0, error_string(err)])
	quit(0 if err == OK and not samples.is_empty() else 1)
