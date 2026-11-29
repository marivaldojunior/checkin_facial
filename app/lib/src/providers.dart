import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

import 'ambiente.dart';
import 'infra/fonte_de_rostos_nativa.dart';
import 'infra/fonte_permissao_camera_nativa.dart';

/// Ambiente do build (flavor). Nos testes, troque com `overrideWithValue`.
final ambienteProvider = Provider<Ambiente>((ref) => Ambiente.atual);

/// Fonte da permissão de câmera. Nos testes, use a `FontePermissaoCameraFake`.
final fontePermissaoCameraProvider = Provider<FontePermissaoCamera>(
  (ref) => FontePermissaoCameraNativa(),
);

/// Estado atual da permissão de câmera.
final permissaoCameraProvider = FutureProvider<PermissaoCamera>(
  (ref) => ref.watch(fontePermissaoCameraProvider).status(),
);

/// Fonte dos rostos detectados. Nos testes, use a `FonteDeRostosFake`.
final fonteDeRostosProvider = Provider<FonteDeRostos>(
  (ref) => FonteDeRostosNativa(),
);

/// Último frame analisado (o `StreamProvider` guarda só o mais recente).
final frameDeRostosProvider = StreamProvider<FrameDeRostos>(
  (ref) => ref.watch(fonteDeRostosProvider).frames,
);
