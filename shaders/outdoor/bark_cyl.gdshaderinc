// Proiezione cilindrica della corteccia attorno all'asse del tronco, senza
// cucitura: due proiezioni ruotate di mezzo giro (ognuna ha la sua chiusura dal
// lato opposto dell'altra) sfumate dove ciascuna si chiude. La usano sia la
// corteccia degli alberi del bosco (tree_bark.gdshaderinc) sia la fascia SDF
// degli alberi da abbattere (felling_wood.gdshader): stesse formule, stesso aspetto.
// p: punto in metri nel sistema dell'albero (asse lungo Y), tile: metri per ripetizione.

void bark_cyl_uv(vec3 p, float tile, out vec2 uv_a, out vec2 uv_b, out float w_b) {
	float r = length(p.xz);
	float ang_a = atan(p.z, p.x);        // si chiude a -x
	float ang_b = atan(-p.z, -p.x);      // si chiude a +x
	uv_a = vec2(ang_a * r / tile, p.y / tile);
	uv_b = vec2(ang_b * r / tile + 0.37, p.y / tile + 0.21);
	// vicino alla chiusura di a (|ang_a| -> pi) si usa b
	w_b = smoothstep(0.55, 0.85, abs(ang_a) / 3.14159265);
}

// (macro e non funzione: Godot non accetta la stessa funzione con texture che
// hanno filtri o "hint" diversi, come colore, normal map e ARM)
#define BARK_CYL(tex, ua, ub, wb) mix(texture(tex, ua), texture(tex, ub), wb)
