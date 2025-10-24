import 'dart:convert';
import 'dart:io'; // Import pour la gestion de Fichiers (File)
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart'; // Package pour les images
import 'package:path_provider/path_provider.dart'; // Package pour les chemins
import 'package:shared_preferences/shared_preferences.dart';

// 1. (NOUVEAU) Enum pour définir les différentes méthodes de tri disponibles.
enum SortMethod {
  updatedAtDescending, // Le plus récent en premier (défaut)
  updatedAtAscending,  // Le plus ancien en premier
  titleAscending,      // Par titre de A à Z
  titleDescending,     // Par titre de Z à A
  createdAtDescending, // Par date de création (récent d'abord)
  createdAtAscending,  // Par date de création (ancien d'abord)
}


// --- MODIFICATION DU MODÈLE Note ---
// 1. Ajout de `imagePath` et `category`
class Note {
  String id;
  String title;
  String content;
  DateTime createdAt;
  DateTime updatedAt;
  String? imagePath; // Peut être nul si pas d'image
  String category;  // Une catégorie est maintenant obligatoire

  Note({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
    this.imagePath,
    this.category = 'Aucune', // Catégorie par défaut
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'imagePath': imagePath,
    'category': category,
  };

  factory Note.fromJson(Map<String, dynamic> json) => Note(
    id: json['id'],
    title: json['title'],
    content: json['content'],
    createdAt: DateTime.parse(json['createdAt']),
    updatedAt: DateTime.parse(json['updatedAt']),
    imagePath: json['imagePath'],
    category: json['category'] ?? 'Aucune', // Gestion pour les anciennes notes
  );
}

// Les classes main(), NotesApp, _NotesAppState et NotesStorage restent inchangées structurellement
void main() {
  runApp(const NotesApp());
}

class NotesApp extends StatefulWidget {
  const NotesApp({Key? key}) : super(key: key);

  @override
  State<NotesApp> createState() => _NotesAppState();
}

class _NotesAppState extends State<NotesApp> {
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDarkMode = prefs.getBool('isDarkMode');
    if (isDarkMode != null) {
      setState(() {
        _themeMode = isDarkMode ? ThemeMode.dark : ThemeMode.light;
      });
    }
  }

  void _toggleTheme() async {
    final newThemeMode =
    _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    setState(() {
      _themeMode = newThemeMode;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDarkMode', newThemeMode == ThemeMode.dark);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Editeur de Notes',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.light,
        ),
        cardTheme: CardThemeData(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.dark,
        ),
        cardTheme: CardThemeData(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      home: NotesListScreen(onToggleTheme: _toggleTheme),
    );
  }
}

class NotesStorage {
  static const String _key = 'notes_data_v3'; // Versionnée pour éviter les conflits

  static Future<List<Note>> loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final String? notesJson = prefs.getString(_key);

    if (notesJson == null) return [];

    final List<dynamic> decoded = jsonDecode(notesJson);
    final notes = decoded.map((json) => Note.fromJson(json)).toList();
    notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return notes;
  }

  static Future<void> saveNotes(List<Note> notes) async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(notes.map((n) => n.toJson()).toList());
    await prefs.setString(_key, encoded);
  }
}

// --- MODIFICATIONS IMPORTANTES DANS L'ÉCRAN D'ACCUEIL ---
class NotesListScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;

  const NotesListScreen({Key? key, required this.onToggleTheme}) : super(key: key);

  @override
  State<NotesListScreen> createState() => _NotesListScreenState();
}

class _NotesListScreenState extends State<NotesListScreen> {
  List<Note> _allNotes = [];
  bool _isLoading = true;

  List<Note> _filteredNotes = [];
  final TextEditingController _searchController = TextEditingController();
  bool _isGridView = false;

  // 2.2 Nouvel état pour le filtre de catégorie
  String? _selectedCategoryFilter;

  // 2.3(NOUVEAU) État pour mémoriser la méthode de tri actuelle.
  SortMethod _currentSortMethod = SortMethod.updatedAtDescending; // Tri par défaut


  @override
  void initState() {
    super.initState();
    _loadNotes();
    _searchController.addListener(_applyFilters);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadNotes() async {
    final notes = await NotesStorage.loadNotes();
    setState(() {
      _allNotes = notes;
      _applyFilters();
      _isLoading = false;
    });
  }

  Future<void> _saveNotes() async {
    await NotesStorage.saveNotes(_allNotes);
  }

  // 3. Fonction de filtrage globale (recherche + catégorie)
  void _applyFilters() {
    final query = _searchController.text.toLowerCase();
    setState(() {

      // --- ÉTAPE DE TRI ---
      // On trie la liste de base "_allNotes" avant toute autre chose.
      _allNotes.sort((a, b) {
        switch (_currentSortMethod) {
          case SortMethod.updatedAtAscending:
            return a.updatedAt.compareTo(b.updatedAt);
          case SortMethod.titleAscending:
            return a.title.toLowerCase().compareTo(b.title.toLowerCase());
          case SortMethod.titleDescending:
            return b.title.toLowerCase().compareTo(a.title.toLowerCase());
          case SortMethod.createdAtDescending:
            return b.createdAt.compareTo(a.createdAt);
          case SortMethod.createdAtAscending:
            return a.createdAt.compareTo(b.createdAt);
          case SortMethod.updatedAtDescending: // Défaut
          default:
            return b.updatedAt.compareTo(a.updatedAt);
        }
      });

      var notesToFilter = _allNotes;

      // Filtre par catégorie
      if (_selectedCategoryFilter != null) {
        notesToFilter = notesToFilter
            .where((note) => note.category == _selectedCategoryFilter)
            .toList();
      }

      // Filtre par recherche
      if (query.isNotEmpty) {
        notesToFilter = notesToFilter.where((note) {
          final titleMatch = note.title.toLowerCase().contains(query);
          final contentMatch = note.content.toLowerCase().contains(query);
          return titleMatch || contentMatch;
        }).toList();
      }

      _filteredNotes = notesToFilter;
    });
  }

  void _addNote() async {
    final result = await Navigator.push<Note>(
      context,
      MaterialPageRoute(builder: (context) => const NoteEditorScreen()),
    );

    if (result != null) {
      setState(() {
        _allNotes.insert(0, result);
        _applyFilters();
      });
      _saveNotes();
      _showSnackBar('Note créée avec succès');
    }
  }

  void _editNote(Note note) async {
    final indexInAllNotes = _allNotes.indexWhere((n) => n.id == note.id);
    if (indexInAllNotes == -1) return;

    final result = await Navigator.push<Note>(
      context,
      MaterialPageRoute(builder: (context) => NoteEditorScreen(note: note)),
    );
    if (result != null) {
      setState(() {
        _allNotes[indexInAllNotes] = result;
        _allNotes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        _applyFilters();
      });
      _saveNotes();
      _showSnackBar('Note modifiée avec succès');
    }
  }

  void _deleteNote(Note noteToDelete) async {
    final indexInAllNotes = _allNotes.indexWhere((n) => n.id == noteToDelete.id);
    if (indexInAllNotes == -1) return;

    // Supprimer l'image associée s'il y en a une
    if (noteToDelete.imagePath != null) {
      try {
        final file = File(noteToDelete.imagePath!);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        print("Erreur lors de la suppression de l'image: $e");
      }
    }

    setState(() {
      _allNotes.removeAt(indexInAllNotes);
      _applyFilters();
    });
    _saveNotes();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Note supprimée'),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () {
            setState(() {
              _allNotes.insert(indexInAllNotes, noteToDelete);
              _applyFilters();
            });
            _saveNotes();
          },
        ),
        behavior: SnackBarBehavior.floating,
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // 4. Extraire les catégories uniques pour le filtre
    final categories =
    _allNotes.map((e) => e.category).toSet().toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes Notes',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(
                _isGridView ? Icons.view_list_outlined : Icons.grid_view_outlined),
            onPressed: () => setState(() => _isGridView = !_isGridView),
            tooltip: _isGridView ? 'Afficher en liste' : 'Afficher en grille',
          ),
          IconButton(
            icon: const Icon(Icons.brightness_6_outlined),
            onPressed: widget.onToggleTheme,
            tooltip: 'Changer le thème',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0).copyWith(bottom: 8),
            child: Row(
              children: [

            // 4. (NOUVEAU) Bouton de menu pour le tri
            PopupMenuButton<SortMethod>(
            icon: const Icon(Icons.sort),
      tooltip: 'Trier les notes',
      onSelected: (SortMethod result) {
        setState(() {
          _currentSortMethod = result;
          _applyFilters(); // Appliquer immédiatement le nouveau tri
        });
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<SortMethod>>[
        const PopupMenuItem<SortMethod>(
          value: SortMethod.updatedAtDescending,
          child: Text('Par date de modification (récent)'),
        ),
        const PopupMenuItem<SortMethod>(
          value: SortMethod.updatedAtAscending,
          child: Text('Par date de modification (ancien)')
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<SortMethod>(
          value: SortMethod.titleAscending,
          child: Text('Par titre (A-Z)'),
        ),
        const PopupMenuItem<SortMethod>(
          value: SortMethod.titleDescending,
          child: Text('Par titre (Z-A)'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<SortMethod>(
          value: SortMethod.createdAtDescending,
          child: Text('Par date de création (récent)'),
        ),
        const PopupMenuItem<SortMethod>(
          value: SortMethod.createdAtAscending,
          child: Text('Par date de création (ancien)'),
        ),
      ],
            ),
                const SizedBox(width: 8),

                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Rechercher...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: colorScheme.surfaceContainerHighest,
                      contentPadding: const EdgeInsets.symmetric(
                          vertical: 0, horizontal: 20),
                    ),
                  ),
                ),
                // 5. Bouton de filtre par catégorie
                if (categories.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    icon: Icon(
                      _selectedCategoryFilter != null
                          ? Icons.filter_list
                          : Icons.filter_list_off,
                      color: colorScheme.primary,
                    ),
                    onSelected: (String? value) {
                      setState(() {
                        if (_selectedCategoryFilter == value) {
                          _selectedCategoryFilter = null; // Désélectionner
                        } else {
                          _selectedCategoryFilter = value;
                        }
                        _applyFilters();
                      });
                    },
                    itemBuilder: (BuildContext context) {
                      return [
                        ...categories.map((String category) {
                          return CheckedPopupMenuItem<String>(
                            value: category,
                            checked: _selectedCategoryFilter == category,
                            child: Text(category),
                          );
                        }),
                        if (_selectedCategoryFilter != null) ...[
                          const PopupMenuDivider(),
                          PopupMenuItem<String>(
                            value: null,
                            child: const Text('Tout afficher'),
                          ),
                        ]
                      ];
                    },
                  ),
                ]
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredNotes.isEmpty
                ? _buildEmptyState(colorScheme)
                : _buildNotesView(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addNote,
        icon: const Icon(Icons.add),
        label: const Text('Nouvelle note'),
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme) {
    bool isSearching = _searchController.text.isNotEmpty;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSearching ? Icons.search_off : Icons.note_add_outlined,
            size: 100,
            color: colorScheme.primary.withOpacity(0.3),
          ),
          const SizedBox(height: 16),
          Text(
            isSearching ? 'Aucun résultat' : 'Aucune note',
            style: TextStyle(
                fontSize: 24, color: colorScheme.onSurface.withOpacity(0.6)),
          ),
          const SizedBox(height: 8),
          Text(
            isSearching
                ? 'Essayez un autre terme de recherche'
                : 'Appuyez sur + pour créer une note',
            style: TextStyle(
                fontSize: 16, color: colorScheme.onSurface.withOpacity(0.4)),
          ),
        ],
      ),
    );
  }

  Widget _buildNotesView() {
    if (_isGridView) {
      return GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.75, // Ajusté pour l'image
        ),
        itemCount: _filteredNotes.length,
        itemBuilder: (context, index) {
          final note = _filteredNotes[index];
          return _buildNoteCard(note);
        },
      );
    } else {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _filteredNotes.length,
        itemBuilder: (context, index) {
          final note = _filteredNotes[index];
          return _buildNoteCard(note);
        },
      );
    }
  }

  // 6. Mise à jour de la carte pour afficher l'image et la catégorie
  Widget _buildNoteCard(Note note) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasImage = note.imagePath != null && note.imagePath!.isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias, // Important pour que l'image respecte les bords arrondis
      child: InkWell(
        onTap: () => _editNote(note),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasImage)
              Hero(
                tag: 'note_image_${note.id}',
                child: Image.file(
                  File(note.imagePath!),
                  height: 120,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    return const SizedBox(
                      height: 120,
                      child: Center(child: Icon(Icons.broken_image)),
                    );
                  },
                ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (note.category != 'Aucune')
                      Text(
                        note.category.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    if (note.category != 'Aucune') const SizedBox(height: 4),
                    Text(
                      note.title.isEmpty ? 'Sans titre' : note.title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: note.title.isEmpty
                            ? colorScheme.onSurface.withOpacity(0.4)
                            : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (note.content.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Expanded(
                        child: Text(
                          note.content,
                          style: TextStyle(
                              fontSize: 14,
                              color: colorScheme.onSurface.withOpacity(0.7)),
                          overflow: TextOverflow.ellipsis,
                          maxLines: _isGridView ? (hasImage ? 2 : 5) : 2,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDate(note.updatedAt),
                          style:
                          TextStyle(fontSize: 12, color: colorScheme.secondary),
                        ),
                        InkWell(
                          onTap: () => _deleteNote(note),
                          borderRadius: BorderRadius.circular(20),
                          child: const Icon(Icons.delete_outline,
                              color: Colors.redAccent, size: 20),
                        )
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inSeconds < 60) return "À l'instant";
    if (difference.inMinutes < 60) return "Il y a ${difference.inMinutes} min";
    if (difference.inHours < 24 && date.day == now.day)
      return 'Aujourd\'hui, ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    if (difference.inDays == 1 || (difference.inHours < 48 && date.day == now.day - 1))
      return 'Hier';
    return '${date.day}/${date.month}/${date.year}';
  }
}

// --- MODIFICATIONS IMPORTANTES DANS L'ÉCRAN D'ÉDITION ---
class NoteEditorScreen extends StatefulWidget {
  final Note? note;

  const NoteEditorScreen({Key? key, this.note}) : super(key: key);

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  late TextEditingController _titleController;
  late TextEditingController _contentController;
  bool _hasChanges = false;

  // 7. Nouveaux états pour l'image et la catégorie
  String? _imagePath;
  String _selectedCategory = 'Aucune';
  final List<String> _categories = ['Aucune', 'Travail', 'Personnel', 'Idées'];

  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note?.title ?? '');
    _contentController = TextEditingController(text: widget.note?.content ?? '');

    if (widget.note != null) {
      _imagePath = widget.note!.imagePath;
      _selectedCategory = widget.note!.category;
    }

    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (!_hasChanges) {
      setState(() {
        _hasChanges = true;
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  // 8. Fonction pour choisir une image
  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(source: source);

      if (pickedFile != null) {
        final appDir = await getApplicationDocumentsDirectory();
        final fileName = DateTime.now().millisecondsSinceEpoch.toString();
        final savedImage = await File(pickedFile.path).copy('${appDir.path}/$fileName.jpg');

        setState(() {
          _imagePath = savedImage.path;
          _hasChanges = true;
        });
      }
    } catch (e) {
      _showSnackBar("Erreur lors du choix de l'image: $e");
    }
  }

  void _saveNote() {
    final now = DateTime.now();
    final note = Note(
      id: widget.note?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      title: _titleController.text.trim(),
      content: _contentController.text.trim(),
      createdAt: widget.note?.createdAt ?? now,
      updatedAt: now,
      imagePath: _imagePath,
      category: _selectedCategory,
    );
    Navigator.pop(context, note);
  }

  Future<bool> _onWillPop() async {
    if (!_hasChanges) return true;
    final shouldPop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Quitter sans enregistrer ?'),
        content: const Text('Vos modifications seront perdues.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );
    return shouldPop ?? false;
  }
  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.note == null ? 'Nouvelle note' : 'Modifier la note'),
          actions: [
            // 9. Bouton pour ajouter/modifier l'image
            IconButton(
              icon: Icon(_imagePath == null
                  ? Icons.add_photo_alternate_outlined
                  : Icons.edit_attributes_outlined),
              onPressed: () {
                showModalBottomSheet(
                  context: context,
                  builder: (builder) {
                    return SafeArea(
                      child: Wrap(
                        children: <Widget>[
                          ListTile(
                              leading: const Icon(Icons.photo_library),
                              title: const Text('Galerie'),
                              onTap: () {
                                _pickImage(ImageSource.gallery);
                                Navigator.of(context).pop();
                              }),
                          ListTile(
                            leading: const Icon(Icons.photo_camera),
                            title: const Text('Appareil photo'),
                            onTap: () {
                              _pickImage(ImageSource.camera);
                              Navigator.of(context).pop();
                            },
                          ),
                          if (_imagePath != null)
                            ListTile(
                              leading: const Icon(Icons.delete_forever, color: Colors.redAccent),
                              title: const Text('Supprimer l\'image', style: TextStyle(color: Colors.redAccent)),
                              onTap: () {
                                setState(() {
                                  _imagePath = null;
                                  _hasChanges = true;
                                });
                                Navigator.of(context).pop();
                              },
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
              tooltip: 'Ajouter une image',
            ),
            IconButton(
              icon: const Icon(Icons.check_circle_outline),
              onPressed: _saveNote,
              tooltip: 'Enregistrer',
            ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            children: [
              // 10. Affichage de l'image si elle existe
              if (_imagePath != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16.0),
                  child: Hero(
                    tag: 'note_image_${widget.note?.id ?? ''}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(File(_imagePath!)),
                    ),
                  ),
                ),
              // 11. Sélecteur de catégorie
              DropdownButtonFormField<String>(
                value: _selectedCategory,
                decoration: const InputDecoration(
                  labelText: 'Catégorie',
                  border: InputBorder.none,
                ),
                items: _categories.map((String category) {
                  return DropdownMenuItem<String>(
                    value: category,
                    child: Text(category),
                  );
                }).toList(),
                onChanged: (String? newValue) {
                  setState(() {
                    _selectedCategory = newValue!;
                    _hasChanges = true;
                  });
                },
              ),
              const Divider(),
              TextField(
                controller: _titleController,
                decoration: const InputDecoration(
                  hintText: 'Titre',
                  border: InputBorder.none,
                ),
                style:
                const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: TextField(
                  controller: _contentController,
                  decoration: const InputDecoration(
                    hintText: 'Commencez à écrire...',
                    border: InputBorder.none,
                  ),
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}




/*import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

void main() {
  runApp(const NotesApp());
}

class NotesApp extends StatefulWidget {
  const NotesApp({Key? key}) : super(key: key);

  @override
  State<NotesApp> createState() => _NotesAppState();
}

class _NotesAppState extends State<NotesApp> {
  ThemeMode _themeMode = ThemeMode.light;

  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Notes App',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.light,
        ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.dark,
        ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      home: NotesListScreen(onToggleTheme: _toggleTheme),
    );
  }
}

class Note {
  String id;
  String title;
  String content;
  DateTime createdAt;
  DateTime updatedAt;

  Note({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory Note.fromJson(Map<String, dynamic> json) => Note(
    id: json['id'],
    title: json['title'],
    content: json['content'],
    createdAt: DateTime.parse(json['createdAt']),
    updatedAt: DateTime.parse(json['updatedAt']),
  );
}

class NotesStorage {
  static const String _key = 'notes_data';

  static Future<List<Note>> loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final String? notesJson = prefs.getString(_key);

    if (notesJson == null) return [];

    final List<dynamic> decoded = jsonDecode(notesJson);
    return decoded.map((json) => Note.fromJson(json)).toList();
  }

  static Future<void> saveNotes(List<Note> notes) async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(notes.map((n) => n.toJson()).toList());
    await prefs.setString(_key, encoded);
  }
}

class NotesListScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;

  const NotesListScreen({Key? key, required this.onToggleTheme}) : super(key: key);

  @override
  State<NotesListScreen> createState() => _NotesListScreenState();
}

class _NotesListScreenState extends State<NotesListScreen> with TickerProviderStateMixin {
  List<Note> _notes = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final notes = await NotesStorage.loadNotes();
    setState(() {
      _notes = notes;
      _isLoading = false;
    });
  }

  Future<void> _saveNotes() async {
    await NotesStorage.saveNotes(_notes);
  }

  void _addNote() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const NoteEditorScreen(),
      ),
    );

    if (result != null && result is Note) {
      setState(() {
        _notes.insert(0, result);
      });
      _saveNotes();
      _showSnackBar('Note créée avec succès');
    }
  }

  void _editNote(Note note, int index) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => NoteEditorScreen(note: note),
      ),
    );

    if (result != null && result is Note) {
      setState(() {
        _notes[index] = result;
      });
      _saveNotes();
      _showSnackBar('Note modifiée avec succès');
    }
  }

  void _deleteNote(int index) {
    final note = _notes[index];
    setState(() {
      _notes.removeAt(index);
    });
    _saveNotes();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Note supprimée'),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () {
            setState(() {
              _notes.insert(index, note);
            });
            _saveNotes();
          },
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes Notes', style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.brightness_6),
            onPressed: widget.onToggleTheme,
            tooltip: 'Changer le thème',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _notes.isEmpty
          ? Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.note_add,
              size: 100,
              color: colorScheme.primary.withOpacity(0.3),
            ),
            const SizedBox(height: 16),
            Text(
              'Aucune note',
              style: TextStyle(
                fontSize: 24,
                color: colorScheme.onSurface.withOpacity(0.6),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Appuyez sur + pour créer une note',
              style: TextStyle(
                fontSize: 16,
                color: colorScheme.onSurface.withOpacity(0.4),
              ),
            ),
          ],
        ),
      )
          : ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _notes.length,
        itemBuilder: (context, index) {
          final note = _notes[index];
          return TweenAnimationBuilder(
            duration: Duration(milliseconds: 300 + (index * 50)),
            tween: Tween<double>(begin: 0, end: 1),
            builder: (context, double value, child) {
              return Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, 20 * (1 - value)),
                  child: child,
                ),
              );
            },
            child: Dismissible(
              key: Key(note.id),
              background: Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(16),
                ),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete, color: Colors.white, size: 32),
              ),
              direction: DismissDirection.endToStart,
              onDismissed: (_) => _deleteNote(index),
              child: Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: InkWell(
                  onTap: () => _editNote(note, index),
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                note.title.isEmpty ? 'Sans titre' : note.title,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: note.title.isEmpty
                                      ? colorScheme.onSurface.withOpacity(0.4)
                                      : null,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _deleteNote(index),
                              color: Colors.red,
                            ),
                          ],
                        ),
                        if (note.content.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            note.content,
                            style: TextStyle(
                              fontSize: 14,
                              color: colorScheme.onSurface.withOpacity(0.7),
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          _formatDate(note.updatedAt),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addNote,
        icon: const Icon(Icons.add),
        label: const Text('Nouvelle note'),
        elevation: 4,
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inDays == 0) {
      return 'Aujourd\'hui ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    } else if (difference.inDays == 1) {
      return 'Hier';
    } else if (difference.inDays < 7) {
      return 'Il y a ${difference.inDays} jours';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }
}

class NoteEditorScreen extends StatefulWidget {
  final Note? note;

  const NoteEditorScreen({Key? key, this.note}) : super(key: key);

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  late TextEditingController _titleController;
  late TextEditingController _contentController;
  bool _hasChanges = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note?.title ?? '');
    _contentController = TextEditingController(text: widget.note?.content ?? '');

    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (!_hasChanges) {
      setState(() {
        _hasChanges = true;
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _saveNote() {
    final now = DateTime.now();
    final note = Note(
      id: widget.note?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      title: _titleController.text.trim(),
      content: _contentController.text.trim(),
      createdAt: widget.note?.createdAt ?? now,
      updatedAt: now,
    );

    Navigator.pop(context, note);
  }

  Future<bool> _onWillPop() async {
    if (!_hasChanges) return true;

    final shouldPop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Quitter sans enregistrer ?'),
        content: const Text('Vos modifications seront perdues.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );

    return shouldPop ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.note == null ? 'Nouvelle note' : 'Modifier la note'),
          elevation: 0,
          actions: [
            AnimatedOpacity(
              opacity: _hasChanges ? 1.0 : 0.5,
              duration: const Duration(milliseconds: 200),
              child: IconButton(
                icon: const Icon(Icons.check),
                onPressed: _hasChanges ? _saveNote : null,
                tooltip: 'Enregistrer',
              ),
            ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              TextField(
                controller: _titleController,
                decoration: InputDecoration(
                  hintText: 'Titre de la note',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest,
                  contentPadding: const EdgeInsets.all(16),
                ),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: TextField(
                  controller: _contentController,
                  decoration: InputDecoration(
                    hintText: 'Commencez à écrire...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor: colorScheme.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.all(16),
                  ),
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: _hasChanges
            ? FloatingActionButton(
          onPressed: _saveNote,
          child: const Icon(Icons.save),
        )
            : null,
      ),
    );
  }
}*/
