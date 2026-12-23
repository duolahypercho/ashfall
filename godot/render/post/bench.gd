extends RefCounted
## GPU time of this module: python3 tools/lab.py "only=post size=2560x1440" @render/post/bench.gd
## Sums of the post passes: low = 10th percentile of each, mid = median of each.

func run(lab: Node) -> Variant:
	lab.cam("side"); await lab.step(60)
	var b: Dictionary = await lab.bench(160)
	var low := 0.0; var mid := 0.0; var parts := {}
	for k: String in b:
		if not k.begins_with("post."): continue
		var w := String(b[k]).split(" ", false)        # low x mid y p95 z
		low += float(w[1]); mid += float(w[3]); parts[k.substr(5)] = "%s/%s" % [w[1], w[3]]
	return "post lowest %.3f  median %.3f ms at %s  %s" % [low, mid, str(Core.out_size), JSON.stringify(parts)]
