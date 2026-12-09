import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_database.dart';
import '../../../data/repositories/postal_office_repository.dart';
import '../../../data/repositories/subscriber_repository.dart';
import '../../../mailing/mailing_layout.dart';
import '../../../mailing/mailing_pdf.dart';
import '../../../mailing/mailing_pdf_file.dart';
import '../../../mailing/mailing_pdf_preview.dart';
import '../../../mailing/mailing_pdf_printer.dart';
import '../../../providers/database_provider.dart';

export '../../../mailing/mailing_layout.dart';
export '../../../data/repositories/subscriber_repository.dart'
    show MailingListFilter;

final mailingPdfProvider = Provider<MailingPdf>((ref) => MailingPdf());
final mailingPdfFileProvider = Provider<MailingPdfFile>(
  (ref) => MailingPdfFile(),
);
final mailingPdfPrinterProvider = Provider<MailingPdfPrinter>(
  (ref) => MailingPdfPrinter(),
);

enum PdfOutputAction { print, save }

enum MailingListTab { full, selectable }

final mailingListViewModelProvider = Provider.autoDispose<MailingListViewModel>(
  (ref) {
    final model = MailingListViewModel(
      ref.watch(subscriberRepositoryProvider),
      postalOfficeRepository: ref.watch(postalOfficeRepositoryProvider),
      pdf: ref.watch(mailingPdfProvider),
      file: ref.watch(mailingPdfFileProvider),
      printer: ref.watch(mailingPdfPrinterProvider),
    );
    ref.onDispose(model.dispose);
    return model;
  },
);

class MailingListViewModel extends ChangeNotifier {
  MailingListViewModel(
    this._repository, {
    this.postalOfficeRepository,
    MailingPdf? pdf,
    MailingPdfFile? file,
    MailingPdfPrinter? printer,
  }) : _pdf = pdf ?? MailingPdf(),
       _file = file ?? MailingPdfFile(),
       _printer = printer ?? MailingPdfPrinter() {
    _loadPostalOffices();
    refresh();
  }

  final SubscriberRepository _repository;
  final PostalOfficeRepository? postalOfficeRepository;
  final MailingPdf _pdf;
  final MailingPdfFile _file;
  final MailingPdfPrinter _printer;
  List<MailingListEntry> _entries = [];
  List<MailingListEntry> _rows = [];
  List<MailingListEntry> get rows => _rows;
  MailingListTab activeTab = MailingListTab.full;
  final Set<int> _selectedIds = <int>{};
  String selectionSearch = '';
  bool showSelectedOnly = false;

  int get selectedCount => _selectedIds.length;
  bool isSelected(int subscriberId) => _selectedIds.contains(subscriberId);
  bool get allVisibleSelected =>
      selectableRows.isNotEmpty &&
      selectableRows.every((row) => _selectedIds.contains(row.subscriberId));

  List<MailingListEntry> get selectableRows {
    final query = selectionSearch.trim();
    return _rows
        .where((row) {
          if (showSelectedOnly && !_selectedIds.contains(row.subscriberId)) {
            return false;
          }
          if (query.isEmpty) return true;
          return _matchesSelectionSearch(row, query);
        })
        .toList(growable: false);
  }

  List<MailingListEntry> get targetRows => switch (activeTab) {
    MailingListTab.full => _rows,
    MailingListTab.selectable =>
      _rows
          .where((row) => _selectedIds.contains(row.subscriberId))
          .toList(growable: false),
  };

  List<MailingListEntry> get incompleteRows =>
      targetRows.where((row) => row.hasIncompleteMailingDetails).toList();
  int get total => _rows.length;
  int get incompleteCount => incompleteRows.length;

  List<PostalOffice> activePostalOffices = [];
  int? selectedPostalOfficeId;
  List<PostalOfficeRule>? _selectedPostalOfficeRules;

  PostalOffice? get selectedPostalOffice {
    final id = selectedPostalOfficeId;
    if (id == null) return null;
    return activePostalOffices.where((o) => o.id == id).firstOrNull;
  }

  MailingOrientation orientation = MailingOrientation.portrait;
  MailingLabelSize labelSize = MailingLabelSize.small;
  MailingOrdering ordering = MailingOrdering.name;
  MailingListFilter filter = MailingListFilter.active;
  bool cuttingGuides = true;
  bool loading = true;
  String? error;
  PdfOutputAction? outputAction;
  bool get outputBusy => outputAction != null;
  String? outputMessage;
  String? outputError;
  MailingPdfPreview? preview;
  bool previewing = false;
  bool previewInvalidated = false;
  String? previewError;
  List<MailingListEntry> fittingFailures = const [];
  bool get canPreview =>
      !_disposed &&
      !loading &&
      error == null &&
      targetRows.isNotEmpty &&
      !outputBusy &&
      !previewing &&
      fittingFailures.isEmpty;
  bool get canOutput => preview != null && canPreview;
  int _request = 0;
  int _previewRequest = 0;
  bool _disposed = false;

  void changeTab(MailingListTab tab) {
    if (outputBusy || activeTab == tab) return;
    activeTab = tab;
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
  }

  void changeSelectionSearch(String value) {
    if (selectionSearch == value) return;
    selectionSearch = value;
    notifyListeners();
  }

  void toggleShowSelectedOnly([bool? value]) {
    final next = value ?? !showSelectedOnly;
    if (showSelectedOnly == next) return;
    showSelectedOnly = next;
    notifyListeners();
  }

  void toggleSubscriber(int subscriberId) {
    if (outputBusy) return;
    if (!_selectedIds.add(subscriberId)) {
      _selectedIds.remove(subscriberId);
    }
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
  }

  void selectAllVisible() {
    if (outputBusy) return;
    final previousCount = _selectedIds.length;
    _selectedIds.addAll(selectableRows.map((row) => row.subscriberId));
    if (_selectedIds.length == previousCount) return;
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
  }

  void clearSelection() {
    if (outputBusy || _selectedIds.isEmpty) return;
    _selectedIds.clear();
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
  }

  static final _prefixedNumberPattern = RegExp(
    r'^sub-(\d+)$',
    caseSensitive: false,
  );

  bool _matchesSelectionSearch(MailingListEntry entry, String query) {
    final normalized = query.toLowerCase();
    if (entry.name.toLowerCase().contains(normalized)) return true;
    if (entry.displayNumber.toLowerCase().contains(normalized)) return true;
    if ((entry.postalAddress ?? '').toLowerCase().contains(normalized)) {
      return true;
    }
    if ((entry.postalCode ?? '').toLowerCase().contains(normalized)) {
      return true;
    }
    final prefixedMatch = _prefixedNumberPattern.firstMatch(query);
    if (prefixedMatch != null) {
      final parsed = int.tryParse(prefixedMatch.group(1)!);
      if (parsed != null && parsed == entry.subscriberId) return true;
    }
    return false;
  }

  void changeOrientation(MailingOrientation value) {
    if (outputBusy) return;
    orientation = value;
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
  }

  void changeLabelSize(MailingLabelSize value) {
    if (outputBusy) return;
    labelSize = value;
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
  }

  void changeOrdering(MailingOrdering value) {
    if (outputBusy) return;
    ordering = value;
    _invalidatePreview();
    _orderRows();
    notifyListeners();
  }

  void changeCuttingGuides(bool value) {
    if (outputBusy) return;
    cuttingGuides = value;
    _invalidatePreview();
    notifyListeners();
  }

  void changeFilter(MailingListFilter value) {
    if (outputBusy || filter == value) return;
    filter = value;
    refresh();
  }

  Future<void> changePostalOffice(int? officeId) async {
    if (outputBusy || selectedPostalOfficeId == officeId) return;
    selectedPostalOfficeId = officeId;
    _invalidatePreview();
    fittingFailures = const [];
    loading = true;
    notifyListeners();
    if (officeId != null && postalOfficeRepository != null) {
      try {
        _selectedPostalOfficeRules =
            await postalOfficeRepository!.getRulesForOffice(officeId);
      } catch (_) {
        _selectedPostalOfficeRules = null;
      }
    } else {
      _selectedPostalOfficeRules = null;
    }
    await _fetchRows();
  }

  Future<void> _loadPostalOffices() async {
    if (postalOfficeRepository == null) return;
    try {
      final offices = await postalOfficeRepository!.getActiveOffices();
      if (_disposed) return;
      activePostalOffices = offices;
      if (selectedPostalOfficeId != null &&
          !offices.any((o) => o.id == selectedPostalOfficeId)) {
        selectedPostalOfficeId = null;
        _selectedPostalOfficeRules = null;
        await _fetchRows();
      } else {
        notifyListeners();
      }
    } catch (_) {}
  }

  void _orderRows() {
    final sorted = [..._entries];
    if (ordering == MailingOrdering.postalCode) {
      sorted.sort((a, b) {
        if (a.isPostalCodeMissing != b.isPostalCodeMissing) {
          return a.isPostalCodeMissing ? 1 : -1;
        }
        final comparison = a.isPostalCodeMissing
            ? 0
            : a.postalCode!.trim().compareTo(b.postalCode!.trim());
        return comparison != 0
            ? comparison
            : a.subscriberId.compareTo(b.subscriberId);
      });
    }
    _rows = List.unmodifiable(sorted);
  }

  Future<void> refresh() async {
    if (outputBusy) return;
    _loadPostalOffices();
    if (selectedPostalOfficeId != null && postalOfficeRepository != null) {
      try {
        _selectedPostalOfficeRules =
            await postalOfficeRepository!.getRulesForOffice(
              selectedPostalOfficeId!,
            );
      } catch (_) {}
    }
    await _fetchRows();
  }

  Future<void> _fetchRows() async {
    final request = ++_request;
    loading = true;
    error = null;
    _invalidatePreview();
    fittingFailures = const [];
    notifyListeners();
    try {
      final entries = await _repository.getMailingList(
        filter: filter,
        postalOfficeRules: _selectedPostalOfficeRules,
      );
      if (_disposed || request != _request) return;
      _entries = entries;
      final validIds = _entries.map((entry) => entry.subscriberId).toSet();
      _selectedIds.retainWhere(validIds.contains);
      _orderRows();
    } catch (_) {
      if (_disposed || request != _request) return;
      error = 'Unable to load the mailing list.';
    }
    loading = false;
    notifyListeners();
  }

  void _invalidatePreview() {
    _previewRequest++;
    previewInvalidated = previewInvalidated || preview != null || previewing;
    preview = null;
    previewing = false;
    previewError = null;
    outputMessage = null;
    outputError = null;
  }

  Future<void> previewPdf() async {
    if (!canPreview) return;
    final snapshot = MailingPdfSnapshot(
      subscribers: targetRows,
      layout: MailingLayout(orientation: orientation, labelSize: labelSize),
      ordering: ordering,
      cuttingGuides: cuttingGuides,
    );
    final request = ++_previewRequest;
    preview = null;
    previewing = true;
    previewError = null;
    outputMessage = null;
    outputError = null;
    notifyListeners();
    try {
      final bytes = await _pdf.generate(
        subscribers: snapshot.subscribers,
        layout: snapshot.layout,
        cuttingGuides: snapshot.cuttingGuides,
      );
      if (_disposed || request != _previewRequest) return;
      preview = MailingPdfPreview(snapshot: snapshot, bytes: bytes);
      previewInvalidated = false;
    } on MailingTextFitFailure catch (failure) {
      if (_disposed || request != _previewRequest) return;
      fittingFailures = failure.subscribers;
      previewError =
          'Preview blocked. Correct the listed subscribers or choose a larger label.';
    } catch (_) {
      if (_disposed || request != _previewRequest) return;
      previewError =
          'Unable to generate the preview. Select Generate list to try again.';
    }
    previewing = false;
    notifyListeners();
  }

  Future<void> savePdf() => _outputPdf(PdfOutputAction.save);

  Future<void> printPdf() => _outputPdf(PdfOutputAction.print);

  Future<void> _outputPdf(PdfOutputAction action) async {
    if (!canOutput) return;
    final document = preview!;
    outputAction = action;
    outputMessage = null;
    outputError = null;
    notifyListeners();
    try {
      final completed = action == PdfOutputAction.print
          ? await _printer.printPdf(document)
          : await _file.save(document.bytes);
      if (_disposed) return;
      outputMessage = action == PdfOutputAction.print
          ? (completed ? 'Print job submitted.' : 'Print canceled.')
          : (completed ? 'PDF saved.' : 'Save canceled.');
    } catch (_) {
      if (_disposed) return;
      outputError = action == PdfOutputAction.print
          ? 'Unable to print the PDF. Check your printer and try Print PDF again.'
          : 'Unable to save the PDF. Choose a writable location and try Save PDF again.';
    } finally {
      if (!_disposed) {
        outputAction = null;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _request++;
    _previewRequest++;
    super.dispose();
  }
}
