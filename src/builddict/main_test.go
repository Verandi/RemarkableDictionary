package main

import "testing"

func TestQuotation(t *testing.T) {
	for _, c := range []struct {
		text, ref, kind string
		english, want   bool
	}{
		{"I would like to live free from care in the mountains.", "", "example", true, false},
		{"Until then his life had consisted of low-paying jobs.", "", "quotation", true, true},
		{"Until then his life had consisted of low-paying jobs.", "", "", true, true},
		{"superare la soglia di una velocità", "", "", false, false},
		{"Una frase breve.", "Italo Calvino, 1957", "", false, true},
		{"… der heiterste Himmel (Friedrich Schiller, Der Geisterseher)", "", "", false, true},
		{"La donzelletta vien dalla campagna — Leopardi", "", "", false, true},
		{"Antón, Antón,\nAntón Pirulero", "", "", false, true},
		{"1871, Review of a grammar", "", "", false, true},
	} {
		if got := quotation(c.text, c.ref, c.kind, c.english); got != c.want {
			t.Errorf("%q: got %v", c.text, got)
		}
	}
}
