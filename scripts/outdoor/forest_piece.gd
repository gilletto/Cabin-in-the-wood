@tool
extends Node3D
## Un pezzo di bosco messo a mano nell'editor (scene in scenes/forest/pieces/):
## un albero, un sasso, un ceppo, una pianta. Si trascina nella scena del bosco
## (sotto "AMano"), si sposta, si ruota, si model_scale.
## In gioco il bosco (forest.gd) lo "assorbe": diventa uguale a quelli sparsi da
## solo (disegnato insieme agli altri, foto da lontano, abbattibile con l'ascia se
## è un albero adulto) e lo spargimento automatico gli lascia posto attorno.
## Qui nell'editor si vede il model vero; il nodo stesso in gioco sparisce.

enum Kind { TREE, SOLID, PLANT }

## TREE: un albero (EZ-Tree). SOLID: sasso, ceppo, tronco (ci si sbatte contro).
## PLANT: felce, cespuglio, erba (ci si passa attraverso).
@export var kind := Kind.TREE
## Albero: "beech/beech_1.glb" (in assets/nature/trees/). Altro: nome del
## model Poly Haven (in assets/nature/models/), con "mesh_index" per i set.
@export var model := ""
@export var mesh_index := 0
## Scala del model dentro al pezzo (gli abetini sono abeti piccoli).
@export var model_scale := 1.0
## In gioco si appoggia da solo sul terreno (consigliato: il terreno vero si vede
## solo quando gira il gioco).
@export var snap_to_ground := true
## Quanto sink nel terreno (metri), per i sassi mezzi interrati.
@export var sink := 0.0
## Spazio attorno che il bosco automatico lascia libero (metri, 0 = da solo).
@export var clearance := 0.0
## Piante: quanto prende i colori d'autumn (0..1). Distanza di vista (metri, 0 = da solo).
@export_range(0.0, 1.0) var autumn := 0.5
@export var view_distance := 0.0

## Nell'editor non si disegnano i pezzi lontani (sono centinaia lungo il bordo).
const EDITOR_RANGE := 120.0


func _ready() -> void:
	if Engine.is_editor_hint():
		for mi in find_children("*", "GeometryInstance3D", true, false):
			(mi as GeometryInstance3D).visibility_range_end = EDITOR_RANGE


## Il zone_radius "solido" del pezzo nel piano (per lo spargimento): il tronco per gli
## alberi, l'impronta per sassi e piante.
func footprint() -> float:
	if clearance > 0.0:
		return clearance
	var s := global_transform.basis.get_scale()
	var k := maxf(s.x, s.z) * model_scale
	var best := 0.0
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null:
			continue
		var a := m.get_aabb()
		best = maxf(best, maxf(a.size.x, a.size.z) * 0.5)
	return maxf(best * k, 0.2)
