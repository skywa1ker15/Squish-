class_name Geo
extends RefCounted
## Collision shape helpers. Shapes are plain Dictionaries in SCREEN coordinates:
##   {"type": "circle",  "c": Vector2, "r": float}
##   {"type": "capsule", "a": Vector2, "b": Vector2, "r": float}
##   {"type": "poly",    "pts": PackedVector2Array}   # convex, any winding
## sdf() < 0 means the point is inside the shape.


static func circle(c: Vector2, r: float) -> Dictionary:
	return {"type": "circle", "c": c, "r": r}


static func capsule(a: Vector2, b: Vector2, r: float) -> Dictionary:
	return {"type": "capsule", "a": a, "b": b, "r": r}


static func poly(pts: PackedVector2Array) -> Dictionary:
	return {"type": "poly", "pts": pts}


## Oriented rectangle as a convex poly.
static func rect(center: Vector2, size: Vector2, angle: float = 0.0) -> Dictionary:
	var h := size * 0.5
	var pts := PackedVector2Array([Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)])
	for i in 4:
		pts[i] = center + pts[i].rotated(angle)
	return poly(pts)


## Translate a shape by an offset (returns a new dictionary).
static func moved(s: Dictionary, off: Vector2) -> Dictionary:
	match s.type:
		"circle":
			return circle(s.c + off, s.r)
		"capsule":
			return capsule(s.a + off, s.b + off, s.r)
		"poly":
			var pts: PackedVector2Array = s.pts.duplicate()
			for i in pts.size():
				pts[i] += off
			return poly(pts)
	return s


## Signed distance from p to the shape surface (negative inside).
static func sdf(p: Vector2, s: Dictionary) -> float:
	match s.type:
		"circle":
			return p.distance_to(s.c) - s.r
		"capsule":
			return p.distance_to(Geometry2D.get_closest_point_to_segment(p, s.a, s.b)) - s.r
		"poly":
			var pts: PackedVector2Array = s.pts
			var n := pts.size()
			var best := INF
			for i in n:
				var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % n])
				best = minf(best, p.distance_squared_to(q))
			best = sqrt(best)
			return -best if Geometry2D.is_point_in_polygon(p, pts) else best
	return INF


## Outward unit normal of the shape surface nearest to p.
static func normal(p: Vector2, s: Dictionary) -> Vector2:
	match s.type:
		"circle":
			var d: Vector2 = p - s.c
			return d.normalized() if d.length_squared() > 0.0001 else Vector2.UP
		"capsule":
			var q := Geometry2D.get_closest_point_to_segment(p, s.a, s.b)
			var d2: Vector2 = p - q
			if d2.length_squared() > 0.0001:
				return d2.normalized()
			var ab: Vector2 = s.b - s.a
			return ab.orthogonal().normalized() if ab.length_squared() > 0.0001 else Vector2.UP
		"poly":
			var pts: PackedVector2Array = s.pts
			var n := pts.size()
			var best := INF
			var best_q := p
			var best_i := 0
			for i in n:
				var q2 := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % n])
				var dd := p.distance_squared_to(q2)
				if dd < best:
					best = dd
					best_q = q2
					best_i = i
			var inside := Geometry2D.is_point_in_polygon(p, pts)
			if not inside and best > 0.0001:
				return (p - best_q).normalized()
			# Inside (or on edge): outward normal of nearest edge.
			var e := pts[(best_i + 1) % n] - pts[best_i]
			var nrm := e.orthogonal().normalized()
			var centroid := Vector2.ZERO
			for v in pts:
				centroid += v
			centroid /= float(n)
			if nrm.dot(best_q - centroid) < 0.0:
				nrm = -nrm
			return nrm
	return Vector2.UP


## Axis-aligned bounds of a shape.
static func bounds(s: Dictionary) -> Rect2:
	match s.type:
		"circle":
			return Rect2(s.c - Vector2(s.r, s.r), Vector2(s.r, s.r) * 2.0)
		"capsule":
			var r := Rect2(s.a, Vector2.ZERO).expand(s.b)
			return r.grow(s.r)
		"poly":
			var pts: PackedVector2Array = s.pts
			var rr := Rect2(pts[0], Vector2.ZERO)
			for v in pts:
				rr = rr.expand(v)
			return rr
	return Rect2()


static func contains(p: Vector2, s: Dictionary, margin: float = 0.0) -> bool:
	return sdf(p, s) < -margin
