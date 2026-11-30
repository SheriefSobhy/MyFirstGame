# Phone performance: baseline (main before the perf pass, frame cap 60)

Device: SM-A245F. 2026-11-30 15:22, commit eb0c2c8.
Each run: autopilot (perf/perf_run.gd), 60 s measured after a 3 s warm-up, invincible, AK Rifle,
sprints + 3 grenades; 'scope' = 4x scope on the AK, aimed in 18-30 s and 42-50 s. New animations.
1% low = frame rate of the slowest 1% of frames. >34 / >50 = frames over 34 / 50 ms. scale = average 3D render scale.

| spec | quality | avg fps | 1% low | worst ms | >34 ms | >50 ms | warm-up worst ms | draws | tris | scale | enemies | temp C |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| zombies yard medium fpp | Medium | 37.2 | 17.9 | 77.1 | 432 | 14 | 238.3 | 284 | 266390 | 0.6 | 7 | 27.1->27.3 |
| zombies town medium fpp | Medium | 41.0 | 20.5 | 72.8 | 243 | 5 | 202.1 | 173 | 187454 | 0.6 | 6 | 27.3->27.5 |
| zombies warehouse medium fpp | Medium | 38.6 | 18.5 | 92.1 | 410 | 11 | 1991.0 | 159 | 83301 | 0.6 | 7 | 27.5->27.8 |
| combat yard medium fpp scope | Medium | 35.5 | 13.0 | 104.5 | 477 | 48 | 244.1 | 265 | 260932 | 0.6 | 4 | 27.8->28.1 |
| combat town medium fpp scope | Medium | 37.7 | 17.9 | 87.5 | 468 | 15 | 247.3 | 158 | 188830 | 0.6 | 4 | 28.1->28.3 |
| combat warehouse medium fpp scope | Medium | 38.8 | 19.6 | 69.5 | 391 | 9 | 250.6 | 169 | 97218 | 0.6 | 4 | 28.3->28.7 |
| mission yard medium fpp | Medium | 36.5 | 21.8 | 50.0 | 500 | 0 | 342.1 | 226 | 184359 | 0.6 | 5 | 28.7->28.9 |
| mission town medium fpp | Medium | 35.8 | 18.9 | 79.8 | 548 | 8 | 517.3 | 274 | 243341 | 0.6 | 6 | 28.9->29.1 |
| mission warehouse medium fpp | Medium | 34.5 | 19.9 | 59.2 | 618 | 8 | 515.1 | 204 | 116840 | 0.6 | 8 | 29.1->29.2 |
| training yard medium fpp scope | Medium | 41.8 | 19.3 | 77.1 | 167 | 12 | 1846.8 | 210 | 71227 | 0.6 | 8 | 29.2->29.4 |
| combat yard medium tpp scope | Medium | 35.7 | 16.3 | 86.0 | 510 | 17 | 256.7 | 215 | 224606 | 0.6 | 4 | 29.4->29.6 |
| combat town medium tpp scope | Medium | 36.3 | 16.8 | 89.3 | 493 | 16 | 341.7 | 170 | 201795 | 0.6 | 4 | 29.6->29.6 |
| combat warehouse medium tpp | Medium | 37.4 | 18.8 | 81.1 | 469 | 11 | 264.0 | 184 | 120890 | 0.6 | 4 | 29.6->29.7 |
| combat yard low fpp | Low | 43.2 | 19.4 | 231.4 | 65 | 6 | 2620.4 | 157 | 122063 | 0.5 | 4 | 29.7->29.7 |
| combat town low fpp | Low | 44.3 | 26.6 | 57.3 | 19 | 2 | 263.1 | 120 | 117716 | 0.5 | 3 | 29.7->30.0 |
| combat warehouse low fpp | Low | 43.6 | 18.0 | 252.5 | 59 | 8 | 2094.7 | 124 | 45813 | 0.5 | 4 | 30.0->30.0 |
| combat yard high fpp scope | High | 20.0 | 4.9 | 321.4 | 1068 | 272 | 4836.3 | 257 | 338118 | 0.8 | 4 | 30.0->30.0 |
| combat town high tpp scope | High | 21.8 | 12.9 | 94.2 | 1206 | 341 | 3080.4 | 177 | 234824 | 0.8 | 4 | 30.0->29.9 |
| combat warehouse high fpp | High | 19.3 | 7.6 | 329.6 | 1120 | 571 | 5793.3 | 221 | 182711 | 0.8 | 4 | 29.9->29.9 |
| zombies town high fpp | High | 23.4 | 13.5 | 110.8 | 1156 | 266 | 314.0 | 191 | 217879 | 0.8 | 5 | 29.9->29.7 |
