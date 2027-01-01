# Task 5 - paired telemetry overhead

## linux-ubunt (paired, each ON run vs the OFF run of the same repetition)

Cells show the median change across pairs, with the range in brackets. Positive = worse.

| Config | Pairs | Throughput loss | p50 | p95 | p99 | CPU per request |
|---|---|---|---|---|---|---|
| 100% short | 3 | +23.7% (+20 to +28) | +31.0% (+27 to +37) | +26.8% (+21 to +40) | +29.1% (+19 to +32) | +47.3% (+38 to +48) |
| 100% long | 3 | +23.5% (+18 to +32) | +29.8% (+25 to +41) | +27.3% (+13 to +54) | +44.6% (+10 to +51) | +46.4% (+40 to +53) |
| 10% short | 3 | +18.3% (+17 to +21) | +25.4% (+23 to +35) | +12.2% (+7 to +29) | +12.3% (+8 to +29) | +30.6% (+29 to +39) |
| 10% long | 3 | +20.0% (+8 to +20) | +25.1% (+13 to +29) | +14.3% (+1 to +24) | +21.1% (+2 to +36) | +26.4% (+24 to +31) |
| 1% short | 3 | +13.7% (+7 to +19) | +18.2% (+11 to +23) | +7.2% (+3 to +24) | +21.1% (-2 to +22) | +24.4% (+22 to +28) |
| 1% long | 3 | +12.0% (+10 to +21) | +21.0% (+12 to +23) | +4.9% (+2 to +33) | +11.6% (+11 to +36) | +30.4% (+18 to +31) |

Pairs used: rep1, rep2, rep3 (reps with an OFF run).

## windows-WIN-VM (paired, each ON run vs the OFF run of the same repetition)

Cells show the median change across pairs, with the range in brackets. Positive = worse.

| Config | Pairs | Throughput loss | p50 | p95 | p99 | CPU per request |
|---|---|---|---|---|---|---|
| 100% short | 2 | +61.9% (+49 to +75) | +348.6% (+66 to +631) | +126.0% (+100 to +152) | +159.0% (+103 to +215) | +277.9% (+156 to +400) |
| 100% long | 2 | +49.5% (+35 to +64) | +181.8% (+67 to +296) | +53.8% (+44 to +63) | +244.9% (+75 to +415) | +162.2% (+69 to +255) |
| 10% short | 2 | +31.0% (+26 to +36) | +79.0% (+43 to +115) | +33.4% (+10 to +57) | +38.0% (+4 to +72) | +82.1% (+80 to +84) |
| 10% long | 2 | +30.1% (+27 to +33) | +65.4% (+45 to +86) | +23.5% (+9 to +38) | +43.5% (+42 to +45) | +60.2% (+52 to +68) |
| 1% short | 2 | +13.7% (+7 to +20) | +51.5% (+21 to +82) | -1.5% (-23 to +20) | -2.8% (-28 to +23) | +41.1% (+41 to +42) |
| 1% long | 2 | -17.4% (-44 to +9) | +7.4% (+5 to +10) | -15.0% (-39 to +9) | -6.6% (-21 to +7) | +4.7% (-10 to +19) |

Pairs used: rep1, rep2, rep4 (reps with an OFF run).
