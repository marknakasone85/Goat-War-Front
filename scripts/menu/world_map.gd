extends RefCounted
## A cartoon world map made in code (2.0.9, for the ending's globe): coarse outlines of the continents and the bigger
## islands, [longitude, latitude] in degrees, drawn into an equirectangular picture (u: longitude -180..180 from the
## left, v: latitude 90..-90 from the top; Godot's SphereMesh wraps it the same way). Not an atlas: close enough for
## kids to find New York, London, Cairo and Tokyo.

const LANDS := [
	# North America
	[-166, 68, -156, 71, -141, 70, -128, 70, -115, 68, -100, 68, -94, 70, -94, 62, -92, 57, -82, 53, -79, 56, -77, 62,
		-72, 62, -65, 60, -61, 56, -56, 52, -60, 47, -66, 44, -70, 43, -70, 41.7, -74, 40.5, -76, 37, -75.5, 35.2,
		-81, 31, -80, 26, -80.5, 25.2, -82, 27, -83, 29.8, -89, 30, -94, 29.5, -97, 27.5, -97.5, 22, -95, 18.5,
		-91, 18.5, -90, 21, -87, 21.5, -88, 16, -84, 11, -79, 9, -77.5, 8, -80, 7.3, -85, 10, -88, 13, -92, 14.5,
		-96, 15.7, -105, 19.5, -106, 23, -109.5, 23, -112, 26, -114.5, 30, -117, 32.5, -120.5, 34.5, -122.5, 37.7,
		-124, 40.5, -124, 46, -123, 48.5, -128, 51, -131, 54.5, -135, 57.5, -140, 59.8, -146, 60.8, -152, 59,
		-158, 57, -163, 55, -158, 58.5, -162, 60, -165, 62.5, -166, 65],
	[-73, 78, -60, 82, -30, 83.5, -18, 81, -20, 75, -22, 70, -32, 68, -40, 65, -43, 60, -48, 61, -52, 65, -54, 68, -58, 75, -66, 76.5],
	[-90, 72, -80, 73.5, -70, 71, -64, 67, -62, 66, -68, 63, -75, 64.5, -80, 69],
	[-120, 76, -95, 80, -80, 83, -65, 82, -75, 77, -90, 75, -105, 73, -118, 72],
	[-118, 69, -104, 69, -101, 72.5, -112, 73, -118, 72],
	[-85, 21.8, -81, 23.1, -77.5, 22, -74.2, 20.2, -77.7, 19.9, -80.5, 21.8],
	[-74.4, 18.4, -72.7, 19.9, -69.5, 19.5, -68.4, 18.5, -71, 18],
	# South America
	[-77.5, 8, -72, 12, -66, 11, -62, 10.5, -58, 7, -52, 5, -50, 1, -48, -1, -44, -2.5, -38, -4, -35, -6, -35, -9,
		-37, -12, -39, -14, -39, -17.5, -40.5, -21, -43, -23, -48, -26, -48.5, -28, -51, -31, -53, -34, -57, -35,
		-58, -38.5, -62, -39, -65, -41, -63.5, -42.5, -65, -45, -67.5, -46.5, -66, -48, -69, -51, -68.5, -53,
		-70, -54.5, -74, -52, -75.5, -47, -73.5, -42, -73.5, -37, -71.5, -30, -70.5, -24, -70.3, -18.5, -75, -15.5,
		-77, -12, -79.5, -8, -81, -5, -80, -1, -79, 1.5, -77.5, 4, -77.3, 7],
	# Europe and Asia (with Arabia and India)
	[-9, 37, -9, 43, -1.5, 43.5, -1, 46, -4.5, 48, -1.5, 49.7, 2, 51, 5, 53, 8.5, 54, 8, 57, 10.5, 57.7, 10.5, 54.5,
		14, 54, 19, 54.5, 21, 57, 24, 57.5, 23.5, 59.5, 28, 60, 22, 60.5, 21.5, 63, 25, 65.5, 21, 64, 17.5, 62,
		18.5, 60, 16, 56.2, 13, 55.5, 11, 58, 10.5, 59.5, 6, 58, 5, 62, 10, 64, 14, 67.5, 19, 70, 26, 71, 31, 70,
		33, 69, 41, 67, 44, 68.5, 53, 68.5, 60, 69.5, 68, 68.5, 73, 72.5, 80, 72.8, 87, 75, 100, 77.5, 105, 77.7,
		113, 73.5, 130, 71, 140, 72.5, 152, 70.8, 160, 69.7, 170, 70, 180, 68.5, 180, 65, 178, 64.5, 173, 61.8,
		170, 60, 163, 57, 162, 54, 156.7, 51, 156, 57, 150, 59.5, 143, 59.3, 137, 54, 140.5, 48, 135, 43.5,
		130, 42.5, 129.5, 40, 128, 35, 126.5, 34.5, 126, 37.5, 124.5, 39.7, 121.5, 39, 122, 37, 122.5, 37, 119, 35,
		121.8, 31.5, 122, 29, 119.5, 25.5, 116, 22.8, 110, 21, 108, 21.5, 106, 19, 108.8, 15.5, 109, 11.5,
		105, 8.6, 103, 10.5, 100, 13.5, 100, 9, 103, 5, 104, 1.3, 101, 2.8, 98.5, 8, 98, 16, 94, 16, 94, 19.5,
		91.5, 22.5, 88, 21.5, 87, 20.8, 85, 19.5, 80.3, 15, 80, 10, 77.5, 8, 76.5, 10, 73, 17, 72.5, 21, 69, 22.5,
		66.5, 25.5, 61.5, 25.2, 57.5, 25.7, 56.5, 27, 52, 27.8, 50, 30, 48, 30, 50, 26, 51.5, 24.2, 56, 26,
		56.5, 24, 59.8, 22.5, 57, 18.8, 55, 17, 52, 16, 48, 13.8, 45, 12.8, 43.3, 12.7, 42.7, 15.5, 39, 21.5,
		35, 28, 34.3, 28, 32.6, 30, 34.5, 31.5, 35, 33, 36, 36.5, 32, 36.2, 28, 36.7, 26.5, 38.5, 26.5, 40.2,
		26, 40.8, 23, 40, 23.5, 38, 22, 36.5, 21, 38.5, 19.5, 40, 19.5, 42, 16, 43.5, 13.5, 45.6, 12.3, 45.3,
		12.5, 44, 14, 42, 16, 41.2, 18.5, 40.2, 16, 38, 15.7, 40, 12, 41.8, 10.5, 43, 8.8, 44.4, 7, 43.6, 3, 43.3,
		3.2, 41.9, 0.5, 40.5, -0.5, 38.5, -2, 36.7, -5.5, 36],
	# Africa
	[-17, 21, -17, 15, -16.5, 12.5, -13.5, 9.5, -11, 6.7, -7.5, 4.4, -2, 4.8, 2, 6.3, 5, 5.8, 6.5, 4.3, 9, 4, 9.8, 2.5,
		9.3, -1, 12, -5, 13.4, -9, 12, -14, 11.8, -17.5, 14.5, -22.5, 15.2, -27, 17, -29.5, 18.4, -34.2, 20, -34.8,
		25.5, -34, 30, -31, 32.5, -28.5, 32.8, -26, 35.5, -24, 35.3, -21.5, 34.7, -19.7, 36.8, -17.8, 40.5, -15,
		40.6, -10.5, 39, -7, 39.4, -4.6, 41.5, -1.8, 44, 1.5, 48, 4.5, 51, 10.5, 51.2, 11.8, 48.5, 11.2, 44, 10.5,
		43.3, 11.5, 41.8, 14.2, 39.5, 15.8, 37.5, 18.5, 36.8, 22, 35.5, 24, 33.8, 27, 32.5, 29.8, 32.5, 31.3, 29, 31,
		25, 31.7, 20, 32, 19.8, 30.5, 15.5, 31.5, 11, 33.2, 10, 37.2, 8.6, 37, 3, 36.8, -2, 35.2, -6, 35.8, -9.8, 31,
		-9.7, 29.5, -13.2, 27.6, -16.5, 24.5],
	[49.3, -12, 50.4, -15.5, 49.5, -17.5, 47.5, -24.8, 45, -25.5, 43.3, -22, 44.4, -16.3, 47, -14.5],
	# islands round Europe
	[-5.7, 50, 1.5, 51.2, 1.7, 52.8, 0, 53.5, -1.5, 55, -2, 56, -1.8, 57.6, -3, 58.6, -5, 58.6, -6.2, 57, -5.5, 55.5,
		-4.8, 54.8, -3, 54, -3, 53.3, -4.7, 52.8, -5.2, 51.7, -3.3, 51.4],
	[-6, 52, -6.2, 54, -7.2, 55.3, -10, 54.3, -10, 51.6, -8, 51.5],
	[-24, 65.5, -22, 66.4, -16, 66.5, -13.5, 65, -18, 63.4, -22.5, 63.8],
	[11, 78.5, 16, 79.8, 22, 80.5, 27, 80, 19, 77, 16, 76.5, 13, 77.5],
	[52, 71, 56, 73.5, 60, 76.5, 68, 77, 58, 74, 55, 71.5],
	[12.4, 38, 15.6, 38.2, 15.1, 36.7],
	# east Asia's islands
	[130, 31, 131.5, 31.5, 132, 33.8, 135, 33.5, 137, 34.5, 140, 35, 141, 38, 142, 40, 141.5, 41.5, 140, 40.5,
		139.8, 38, 137, 37, 136, 35.6, 133, 35.5, 130.9, 34],
	[140, 41.5, 141.5, 45.4, 145.5, 43.3, 143.5, 42],
	[142, 46, 143.5, 49, 142.7, 54.3, 142, 51],
	[120.1, 23, 121, 25.3, 121.9, 24.8, 120.8, 22],
	[80, 10, 82, 7.5, 81, 6, 79.8, 7],
	[120, 18.5, 122.3, 18.4, 122, 14, 124.2, 12.5, 126.5, 7.5, 125.5, 5.8, 122, 7, 123, 10.5, 120.5, 14.5],
	[95.3, 5.6, 98, 4, 104, -1.5, 106, -5.9, 103.5, -5, 100.5, -1, 97, 2.5],
	[109, 1.5, 111, -3, 114.5, -4, 116.5, -2.8, 118.8, 1, 117.5, 4.5, 116, 7, 113, 3.2, 110, 1.7],
	[105.2, -6.8, 108, -6.3, 112.6, -6.9, 114.5, -7.8, 111, -8.2, 106, -7.5],
	[119.5, -5.5, 120.5, 0.5, 124.5, 1.3, 122, -1, 121, -4.5],
	[131, -1.3, 135, -3.3, 138, -1.5, 141, -2.6, 145.7, -5, 147.5, -6.3, 150.5, -10.5, 146, -8.7, 143, -9.2,
		138.5, -8.3, 137.5, -5, 132.7, -4],
	# Australia and New Zealand
	[113.5, -22, 114, -26, 115, -34, 118, -35, 123.5, -33.9, 129, -31.6, 132, -32, 135.5, -34.8, 138, -35.6, 140, -38,
		144, -38.3, 146.3, -39, 150, -37.5, 151.3, -33.8, 153.5, -28, 153, -25, 150.5, -22.5, 146, -19, 145.3, -15,
		143.5, -14, 142.5, -10.8, 141.5, -13.5, 141.6, -17, 140, -17.7, 136, -15.8, 136.8, -12.2, 132.5, -11.4,
		130, -13, 129.3, -15, 126.5, -14, 122.5, -17, 121, -19.5, 117, -20.8],
	[144.6, -40.7, 148.3, -41, 147.5, -43.2, 145.5, -42.8],
	[172.7, -34.4, 175.3, -37, 178.5, -37.7, 177, -39.6, 175, -41.5, 174.6, -39.5, 173.8, -39],
	[172.6, -40.5, 174.3, -41.6, 173, -43.7, 171, -45.8, 168.5, -46.6, 166.5, -45.8, 168, -44, 171.5, -41.8],
	# the Antarctic Peninsula (the rest of Antarctica is everything south of about 70 degrees)
	[-57, -63.5, -60, -64, -64, -66.5, -67, -69, -70, -71, -60, -71],
]
## The dry places, [west, south, east, north]: the Sahara and Arabia, the Gobi, Australia's middle, the American
## south-west, the Kalahari, the Atacama.
const DESERTS := [[-14, 17, 55, 31], [38, 15, 58, 30], [55, 25, 70, 36], [88, 38, 112, 46], [120, -30, 140, -20],
	[-117, 28, -103, 37], [15, -27, 24, -20], [-71, -27, -69, -18]]

## Seas inside the land: water again.
const SEAS := [
	[28, 41.2, 28, 45, 30, 46.5, 33.5, 46, 35, 45.3, 38, 47, 39.5, 44, 41.5, 41.5, 36, 41.6, 31, 41.1],
	[47, 45, 50, 46.8, 53, 45, 51, 42, 53, 40, 54, 37.5, 51, 36.8, 49, 38.5, 49.5, 40.5, 47.5, 42.5],
]


## Where a place is on a unit sphere wrapped like SphereMesh (latitude, longitude in degrees).
static func to_dir(lat: float, lon: float) -> Vector3:
	var a := (lon + 180.0) / 360.0 * TAU
	var c := cos(deg_to_rad(lat))
	return Vector3(sin(a) * c, sin(deg_to_rad(lat)), cos(a) * c)


## The picture: deep blue sea, green and brown land (deserts in the dry belts), white ice at the poles.
static func make_image(w: int, h: int) -> Image:
	var land := PackedByteArray()
	land.resize(w * h)
	land.fill(0)
	for poly: Array in LANDS:
		_fill(land, w, h, poly, 1)
	for poly: Array in SEAS:
		_fill(land, w, h, poly, 0)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var nz := FastNoiseLite.new()
	nz.seed = 9
	nz.frequency = 0.012
	var nz2 := FastNoiseLite.new()
	nz2.seed = 21
	nz2.frequency = 0.05
	for y in h:
		var lat := 90.0 - (float(y) + 0.5) / float(h) * 180.0
		for x in w:
			var n := nz.get_noise_2d(x, y)
			var n2 := nz2.get_noise_2d(x, y) * 0.5
			var is_land := land[y * w + x] == 1 or lat < -70.0 + 3.0 * n
			var col: Color
			if is_land:
				var lon := (float(x) + 0.5) / float(w) * 360.0 - 180.0
				var dry := 0.0
				for d: Array in DESERTS:
					var dx := maxf(0.0, maxf(float(d[0]) - lon, lon - float(d[2])))
					var dy := maxf(0.0, maxf(float(d[1]) - lat, lat - float(d[3])))
					dry = maxf(dry, clampf(1.0 - (dx + dy) / 6.0, 0.0, 1.0))
				dry *= clampf(0.75 + n * 1.5, 0.0, 1.0)
				col = Color(0.25, 0.52, 0.2).lerp(Color(0.18, 0.4, 0.16), clampf(0.5 + n, 0.0, 1.0)).lerp(Color(0.84, 0.72, 0.45), dry)
				col = col.lightened(n2 * 0.25) if n2 > 0.0 else col.darkened(-n2 * 0.25)
				var snow := clampf((absf(lat) - 62.0 + 6.0 * n) / 6.0, 0.0, 1.0)
				col = col.lerp(Color(0.95, 0.97, 1.0), snow)
			else:
				col = Color(0.06, 0.2, 0.45).lerp(Color(0.1, 0.32, 0.6), clampf(0.5 + n * 0.8, 0.0, 1.0))
				if absf(lat) > 80.0 + 3.0 * n:
					col = col.lerp(Color(0.9, 0.94, 1.0), 0.85)       # sea ice
			img.set_pixel(x, y, col)
	return img


## The Earth as a node: the globe with that picture on it, and a thin blue glow round the edge (the ending, the opening).
static func earth(r: float, img: Image) -> Node3D:
	var root := Node3D.new()
	root.name = "Earth"
	var earth := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 128
	sm.rings = 64
	earth.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.75
	m.metallic_specular = 0.3
	earth.material_override = m
	root.add_child(earth)
	# a thin blue glow round the edge: the air
	var air := MeshInstance3D.new()
	var am := SphereMesh.new()
	am.radius = r * 1.035
	am.height = r * 2.07
	am.radial_segments = 96
	am.rings = 48
	air.mesh = am
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, blend_add, depth_draw_never, cull_back;\n" \
		+ "void fragment() {\n\tfloat rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);\n" \
		+ "\tALBEDO = vec3(0.3, 0.55, 1.0) * pow(rim, 4.0) * 1.2;\n}\n"
	var smat := ShaderMaterial.new()
	smat.shader = sh
	air.material_override = smat
	air.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(air)
	return root


## Even-odd scanline fill of one outline into the land mask.
static func _fill(mask: PackedByteArray, w: int, h: int, poly: Array, val: int) -> void:
	var pts := PackedVector2Array()
	for i in range(0, poly.size() - 1, 2):
		pts.append(Vector2((float(poly[i]) + 180.0) / 360.0 * float(w), (90.0 - float(poly[i + 1])) / 180.0 * float(h)))
	var n := pts.size()
	var y0 := h
	var y1 := 0
	for p in pts:
		y0 = mini(y0, int(floor(p.y)))
		y1 = maxi(y1, int(ceil(p.y)))
	for y in range(maxi(0, y0), mini(h, y1 + 1)):
		var sy := float(y) + 0.5
		var xs: Array[float] = []
		for i in n:
			var a := pts[i]
			var b := pts[(i + 1) % n]
			if (a.y <= sy and b.y > sy) or (b.y <= sy and a.y > sy):
				xs.append(a.x + (sy - a.y) / (b.y - a.y) * (b.x - a.x))
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			for x in range(maxi(0, int(round(xs[k]))), mini(w, int(round(xs[k + 1])))):
				mask[y * w + x] = val
