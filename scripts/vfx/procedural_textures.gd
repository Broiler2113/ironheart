class_name ProceduralTextures
extends RefCounted
## Small textures generated at runtime (no image assets): decals and masks.

const SIZE: int = 128


static func decal(kind: StringName) -> ImageTexture:
	var img := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = hash(kind)
	noise.frequency = 0.06
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var c := Vector2(SIZE, SIZE) * 0.5
	match kind:
		&"crack":
			for i: int in 9:
				var p: Vector2 = c
				var a: float = TAU * float(i) / 9.0 + rng.randf_range(-0.3, 0.3)
				for s: int in 26:
					a += rng.randf_range(-0.45, 0.45)
					var q: Vector2 = p + Vector2(cos(a), sin(a)) * 2.6
					_line(img, p, q, maxf(2.2 - float(s) * 0.07, 0.6))
					p = q
		_:
			var blobs: int = 14 if kind == &"blood" else 6
			for y: int in SIZE:
				for x: int in SIZE:
					var d: float = Vector2(x, y).distance_to(c) / (SIZE * 0.5)
					var n: float = noise.get_noise_2d(float(x), float(y)) * 0.35
					var v: float = clampf((0.62 + n - d) * 4.0, 0.0, 1.0)
					if v > 0.0:
						img.set_pixel(x, y, Color(1.0, 1.0, 1.0, v))
			for b: int in blobs:
				var bp := Vector2(rng.randf_range(10.0, SIZE - 10.0), rng.randf_range(10.0, SIZE - 10.0))
				_disc(img, bp, rng.randf_range(1.5, 5.0))
	return ImageTexture.create_from_image(img)


static func _disc(img: Image, p: Vector2, r: float) -> void:
	for y: int in range(maxi(int(p.y - r), 0), mini(int(p.y + r) + 1, SIZE)):
		for x: int in range(maxi(int(p.x - r), 0), mini(int(p.x + r) + 1, SIZE)):
			var a: float = clampf((r - Vector2(x, y).distance_to(p)) * 1.5, 0.0, 1.0)
			if a > img.get_pixel(x, y).a:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))


static func _line(img: Image, a: Vector2, b: Vector2, w: float) -> void:
	var steps: int = int(a.distance_to(b) * 2.0) + 1
	for i: int in steps + 1:
		_disc(img, a.lerp(b, float(i) / float(steps)), w)
