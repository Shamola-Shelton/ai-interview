/// On-device streaming speech models (sherpa-onnx zipformer transducers,
/// English). Files are pinned to a Hugging Face commit and verified against
/// SHA-256 digests (LFS digests from the Hugging Face API; tokens.txt hashed
/// when this list was written, 2026-11-11).
class SpeechModelFile {
  const SpeechModelFile({
    required this.name,
    required this.url,
    required this.sha256,
    required this.bytes,
  });

  final String name;
  final String url;
  final String sha256;
  final int bytes;
}

class SpeechModel {
  const SpeechModel({
    required this.id,
    required this.label,
    required this.description,
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
  });

  final String id;
  final String label;
  final String description;
  final SpeechModelFile encoder;
  final SpeechModelFile decoder;
  final SpeechModelFile joiner;
  final SpeechModelFile tokens;

  List<SpeechModelFile> get files => [encoder, decoder, joiner, tokens];
  int get totalBytes => files.fold(0, (sum, f) => sum + f.bytes);

  /// Changes whenever any pinned digest changes, so stale installs are
  /// detected and re-downloaded.
  String get fingerprint => files.map((f) => f.sha256.substring(0, 12)).join();
}

/// Where an installed model's files are.
class SpeechModelPaths {
  const SpeechModelPaths({
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
  });

  final String encoder;
  final String decoder;
  final String joiner;
  final String tokens;
}

const _hf = 'https://huggingface.co/csukuangfj';
const _tokensSha =
    '49e3c2646595fd907228b3c6787069658f67b17377c60aeb8619c4551b2316fb';

const _rev20m = 'd42f2d9f7ca24806fb667456a18a9f1b60f70d16';
const _base20m =
    '$_hf/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17/resolve/$_rev20m';

const _rev70m = '672fbf1b30579d6585301139bb363f42a0ad4a24';
const _base70m =
    '$_hf/sherpa-onnx-streaming-zipformer-en-2023-06-26/resolve/$_rev70m';

/// Fast default: about 44 MB, runs comfortably in real time on low-end
/// phones.
const fastSpeechModel = SpeechModel(
  id: 'fast',
  label: 'Fast (20M, about 44 MB)',
  description: 'Lowest latency. Good for clearly spoken questions.',
  encoder: SpeechModelFile(
    name: 'encoder.int8.onnx',
    url: '$_base20m/encoder-epoch-99-avg-1.int8.onnx',
    sha256: '3810755ce7c3ab26b42a8bcf39d191308fa27fb0f53358823ba46141d03b7eb3',
    bytes: 42845182,
  ),
  decoder: SpeechModelFile(
    name: 'decoder.onnx',
    url: '$_base20m/decoder-epoch-99-avg-1.onnx',
    sha256: '45a7f940ecfb53d89fa270ad11b88b961e53a317203eb24b1c8e95ed208b0f30',
    bytes: 2092272,
  ),
  joiner: SpeechModelFile(
    name: 'joiner.int8.onnx',
    url: '$_base20m/joiner-epoch-99-avg-1.int8.onnx',
    sha256: 'e085d73b593cf9b0707f370dbd656d58327d3fe36d80d849202ef81df02cb01e',
    bytes: 259572,
  ),
  tokens: SpeechModelFile(
    name: 'tokens.txt',
    url: '$_base20m/tokens.txt',
    sha256: _tokensSha,
    bytes: 5048,
  ),
);

/// More accurate, larger and slower (about 74 MB).
const accurateSpeechModel = SpeechModel(
  id: 'accurate',
  label: 'Accurate (about 74 MB)',
  description: 'Better with accents and uncommon words; a bit more latency.',
  encoder: SpeechModelFile(
    name: 'encoder.int8.onnx',
    url: '$_base70m/encoder-epoch-99-avg-1-chunk-16-left-128.int8.onnx',
    sha256: '563fde436d16cf7607cf408cd6b30909819d03162652ef389c2450ced3f45ac1',
    bytes: 71083163,
  ),
  decoder: SpeechModelFile(
    name: 'decoder.onnx',
    url: '$_base70m/decoder-epoch-99-avg-1-chunk-16-left-128.onnx',
    sha256: '7bf787f90b194b307e5a4ad6a34fadb4e748304c35f78a8d66358a05b13ee6ef',
    bytes: 2092621,
  ),
  joiner: SpeechModelFile(
    name: 'joiner.int8.onnx',
    url: '$_base70m/joiner-epoch-99-avg-1-chunk-16-left-128.int8.onnx',
    sha256: 'd944208d660d67c8d72cd2acaeac971fa5ceb8c80e76c1968148846fedd6e297',
    bytes: 259335,
  ),
  tokens: SpeechModelFile(
    name: 'tokens.txt',
    url: '$_base70m/tokens.txt',
    sha256: _tokensSha,
    bytes: 5048,
  ),
);

const speechModels = [fastSpeechModel, accurateSpeechModel];

SpeechModel speechModelById(String id) =>
    speechModels.firstWhere((m) => m.id == id, orElse: () => fastSpeechModel);
