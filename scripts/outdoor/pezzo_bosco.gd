@tool
extends Node3D
## Un pezzo di bosco messo a mano nell'editor (scene in scenes/bosco/pezzi/):
## un albero, un sasso, un ceppo, una pianta. Si trascina nella scena del bosco
## (sotto "AMano"), si sposta, si ruota, si scala.
## In gioco il bosco (forest.gd) lo "assorbe": diventa uguale a quelli sparsi da
## solo (disegnato insieme agli altri, foto da lontano, abbattibile con l'ascia se
## è un albero adulto) e lo spargimento automatico gli lascia posto attorno.
## Qui nell'editor si vede il modello vero; il nodo stesso in gioco sparisce.

enum Tipo { ALBERO, SOLIDO, PIANTA }

## ALBERO: un albero (EZ-Tree). SOLIDO: sasso, ceppo, tronco (ci si sbatte contro).
## PIANTA: felce, cespuglio, erba (ci si passa attraverso).
@export var tipo := Tipo.ALBERO
## Albero: "faggio/faggio_1.glb" (in assets/nature/alberi/). Altro: nome del
## modello Poly Haven (in assets/nature/modelli/), con "indice" per i set.
@export var modello := ""
@export var indice := 0
## Scala del modello dentro al pezzo (gli abetini sono abeti piccoli).
@export var scala := 1.0
## In gioco si appoggia da solo sul terreno (consigliato: il terreno vero si vede
## solo quando gira il gioco).
@export var segue_terreno := true
## Quanto affonda nel terreno (metri), per i sassi mezzi interrati.
@export var affonda := 0.0
## Spazio attorno che il bosco automatico lascia libero (metri, 0 = da solo).
@export var ingombro := 0.0
## Piante: quanto prende i colori d'autunno (0..1). Distanza di vista (metri, 0 = da solo).
@export_range(0.0, 1.0) var autunno := 0.5
@export var distanza := 0.0

## Nell'editor non si disegnano i pezzi lontani (sono centinaia lungo il bordo).
const EDITOR_RANGE := 120.0


func _ready() -> void:
	if Engine.is_editor_hint():
		for mi in find_children("*", "GeometryInstance3D", true, false):
			(mi as GeometryInstance3D).visibility_range_end = EDITOR_RANGE


## Il raggio "solido" del pezzo nel piano (per lo spargimento): il tronco per gli
## alberi, l'impronta per sassi e piante.
func footprint() -> float:
	if ingombro > 0.0:
		return ingombro
	var s := global_transform.basis.get_scale()
	var k := maxf(s.x, s.z) * scala
	var best := 0.0
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null:
			continue
		var a := m.get_aabb()
		best = maxf(best, maxf(a.size.x, a.size.z) * 0.5)
	return maxf(best * k, 0.2)
