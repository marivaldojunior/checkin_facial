## 0.3.0

- Fase 4 (ADR 0005): `capturarRosto` recorta e alinha o rosto principal do próximo frame pelos olhos (contornos `LEFT_EYE` e `RIGHT_EYE`), com o tamanho e o gabarito vindos do Dart, e devolve os bytes RGB crus e o frame. A conversão YUV → RGB roda só nos pixels do recorte.
- Testes JVM do recorte (`RecorteDeRostoTest`).

## 0.2.0

- Fases 1 a 3 (sem entrada própria): detecção de rosto na câmera frontal com CameraX e ML Kit, e a luminância média de cada frame.
- Base de câmera nova, copiada da Fase 2 do App 2 (ADR 0004): o `targetRotation` segue o display (`DisplayListener`), o modo do preview (FILL/FIT) vem do Dart, e o frame envia o tamanho bruto, a `rotationDegrees`, a lente e a resolução do Preview. O vínculo do preview usa um número para ignorar o `dispose` atrasado. A lente continua a frontal, agora como estado do `CameraController` (`usarLenteFrontal`).

## 0.1.0

- Fase 0: ponte mínima com Pigeon.
