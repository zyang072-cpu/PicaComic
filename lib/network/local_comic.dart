import 'package:pica_comic/foundation/history.dart';
import 'download_model.dart';

class LocalDownloadedComic extends DownloadedItem implements HistoryMixin {
  LocalDownloadedComic(this.id, this.name, this.eps, this.comicSize,
      {List<int>? downloadedEps})
      : downloadedEps = downloadedEps ?? List.generate(eps.length, (i) => i);

  @override
  final String id;
  @override
  final String name;
  @override
  String get title => name;
  @override
  final List<String> eps;
  @override
  final List<int> downloadedEps;
  @override
  double? comicSize;
  @override
  DownloadType get type => DownloadType.local;
  @override
  String get subTitle => '';
  @override
  List<String> get tags => const [];
  @override
  String get target => id;
  @override
  HistoryType get historyType => HistoryType.local;
  @override
  Object? get maxPage => null;
  @override
  String get cover => 'pica-local-cover:$id';

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'local',
        'id': id,
        'name': name,
        'eps': eps,
        'downloadedEps': downloadedEps,
        'size': comicSize,
      };

  factory LocalDownloadedComic.fromJson(Map<String, dynamic> data) =>
      LocalDownloadedComic(data['id'], data['name'],
          List<String>.from(data['eps']), (data['size'] as num?)?.toDouble(),
          downloadedEps: List<int>.from(data['downloadedEps']));
}
