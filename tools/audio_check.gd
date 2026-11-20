## Audio diagnostic: driver state, generated stream validity, and whether playback advances.
## godot --path . tools/audio_check.tscn
extends Node3D


func _ready() -> void:
	print("driver=%s device=%s mix_rate=%d" % [
		AudioServer.get_driver_name(), AudioServer.get_output_device(), AudioServer.get_mix_rate()])
	print("bus_count=%d master_db=%.1f muted=%s" % [
		AudioServer.get_bus_count(), AudioServer.get_bus_volume_db(0), str(AudioServer.is_bus_mute(0))])
	print("devices=%s" % str(AudioServer.get_output_device_list()))
	for kind in ["shot", "heavy", "laser", "rail", "boom", "swing", "hit", "reload", "hurt", "kill"]:
		var s := Sfx.get_stream(kind)
		print("  %-7s len=%.3fs bytes=%d fmt=%d rate=%d stereo=%s" % [
			kind, s.get_length(), s.data.size(), s.format, s.mix_rate, str(s.stereo)])
	var p := AudioStreamPlayer.new()
	p.stream = Sfx.get_stream("heavy")
	add_child(p)
	p.play()
	await get_tree().create_timer(0.25).timeout
	print("playing=%s pos=%.3f  since_mix=%.3f latency=%.3f peakL=%.1f dB" % [
		str(p.playing), p.get_playback_position(), AudioServer.get_time_since_last_mix(),
		AudioServer.get_output_latency(), AudioServer.get_bus_peak_volume_left_db(0, 0)])
	var p3 := AudioStreamPlayer3D.new()
	p3.stream = Sfx.get_stream("heavy")
	p3.unit_size = 6.0
	p3.max_distance = 140.0
	add_child(p3)
	p3.global_position = Vector3(0, 0, -5)
	p3.play()
	await get_tree().create_timer(0.2).timeout
	print("3d playing=%s peakL=%.1f dB" % [str(p3.playing), AudioServer.get_bus_peak_volume_left_db(0, 0)])
	get_tree().quit()
