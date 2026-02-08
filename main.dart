import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
//comment out not needed cuz next import has the same things
//import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
//to include the hive model structure
import 'flashcard_model.dart';

// file imports
import 'package:file_picker/file_picker.dart';
import 'dart:io';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

  Hive.registerAdapter(FlashcardAdapter());
  await Hive.openBox<Flashcard>('flashcardsBox');

  runApp(
    ChangeNotifierProvider(create: (_) => FlashcardProvider(), child: MyApp()),
  );
}

//-----------------------------------------------------------------------------------------------------------------

// flashcards generation actions

class FlashcardProvider with ChangeNotifier {
  late Box<Flashcard> _box;

  FlashcardProvider() {
    // assume Hive.openBox was done in main(); safe to access box here
    _box = Hive.box<Flashcard>('flashcardsBox');
  }

  // expose a live list (UI will re-read when notifyListeners called)
  List<Flashcard> get flashcards => _box.values.toList();

  int currentIndex = 0;
  bool showAnswer = false;

  List<Flashcard> get dueCards => flashcards.where((f) => f.isDue).toList();

  Flashcard? get currentCard =>
      dueCards.isNotEmpty ? dueCards[currentIndex % dueCards.length] : null;

  void revealAnswer() {
    showAnswer = true;
    notifyListeners();
  }

  void nextCard(String rating) {
    final card = currentCard;
    if (card != null) {
      card.applyRating(rating);
      card.save(); // <-- works because Flashcard extends HiveObject
    }
    if (dueCards.isEmpty) return;
    currentIndex = (currentIndex + 1) % dueCards.length;
    showAnswer = false;
    notifyListeners();
  }

  double get progress =>
      dueCards.isEmpty ? 0 : (currentIndex / dueCards.length) * 100;

  void addFlashcard(String q, String a) {
    final card = Flashcard(question: q, answer: a);
    _box.add(card); // persisted immediately
    notifyListeners();
  }

  void deleteFlashcard(Flashcard card) {
    card.delete(); // also persisted
    notifyListeners();
  }

  // generateFlashcardsFromText unchanged, but when it calls addFlashcard those
  // cards are stored in Hive automatically
  Future<void> generateFlashcardsFromText(String subjectText) async {
    final url = Uri.parse("http://172.25.161.40:8000/generate_qna");
    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"text": subjectText}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data["qna"] is List) {
          for (var qa in data["qna"]) {
            addFlashcard(qa["question"], qa["answer"]);
          }
        } else if (data["qna"] is String) {
          final pairs = data["qna"].split(";");
          for (var p in pairs) {
            if (p.trim().isEmpty) continue;
            final lines = p.trim().split("\n");
            String? q, a;
            for (var l in lines) {
              if (l.startsWith("Q ")) q = l.substring(2).trim();
              if (l.startsWith("A ")) a = l.substring(2).trim();
            }
            if (q != null && a != null) {
              addFlashcard(q, a);
            }
          }
        }
      } else {
        print("Backend error: ${response.statusCode}");
      }
    } catch (e) {
      print("Error calling backend: $e");
    }
  }

  // questions from files genration methods

  Future<void> generateFlashcardsFromFile(File file) async {
    final url = Uri.parse("http://172.25.161.40:8000/generate_from_file");

    final request = http.MultipartRequest("POST", url);
    request.files.add(await http.MultipartFile.fromPath("file", file.path));

    try {
      final response = await request.send();

      if (response.statusCode == 200) {
        final body = await response.stream.bytesToString();
        final data = jsonDecode(body);

        for (var qa in data["qna"]) {
          addFlashcard(qa["question"], qa["answer"]);
        }
      } else {
        print("File upload failed");
      }
    } catch (e) {
      print("Error: $e");
    }
  }
}
//} was here

//-----------------------------------------------------------------------------------------------------------------

// -------------------- APP --------------------

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Flashcards',
      theme: ThemeData.dark().copyWith(
        primaryColor: Colors.cyan,
        colorScheme: ColorScheme.dark(primary: Colors.cyan),
      ),
      home: HomeScreen(),
    );
  }
}

// -------------------- SCREENS --------------------

class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FlashcardProvider>(context);
    final card = provider.currentCard;

    return Scaffold(
      appBar: AppBar(title: Text('Flashcards')),
      body: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (card == null) ...[
              Center(child: Text('No cards due!')),
              SizedBox(height: 20),
            ] else ...[
              Card(
                elevation: 8,
                child: Container(
                  width: 300,
                  height: 200,
                  padding: EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(card.question, style: TextStyle(fontSize: 20)),
                      SizedBox(height: 10),
                      if (provider.showAnswer)
                        Text(
                          card.answer,
                          style: TextStyle(
                            fontSize: 18,
                            color: Colors.greenAccent,
                          ),
                        ),
                      SizedBox(height: 10),
                      Text(
                        'Next review: ${card.timeRemaining}',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 20),
              if (!provider.showAnswer)
                ElevatedButton(
                  onPressed: provider.revealAnswer,
                  child: Text('Show Answer'),
                ),
              if (provider.showAnswer)
                Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red,
                          ),
                          onPressed: () => provider.nextCard('again'),
                          child: Text('Bad'),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.yellow,
                          ),
                          onPressed: () => provider.nextCard('hard'),
                          child: Text('Okay'),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.greenAccent,
                          ),
                          onPressed: () => provider.nextCard('good'),
                          child: Text('Good'),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.pinkAccent,
                          ),
                          onPressed: () => provider.nextCard('easy'),
                          child: Text('Great'),
                        ),
                      ],
                    ),
                  ],
                ),
              SizedBox(height: 20),
              LinearProgressIndicator(value: provider.progress / 100),
              SizedBox(height: 20),
            ],
            // Always show Add Cards button
            ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AddCardScreen()),
                );
              },
              child: Text('Go To Add Cards Screen'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => QuizScreen()),
                );
              },
              child: Text("Start Quiz"),
            ),
          ],
        ),
      ),
    );
  }
}

//===============================================================================

class AddCardScreen extends StatefulWidget {
  @override
  _AddCardScreenState createState() => _AddCardScreenState();
}

class _AddCardScreenState extends State<AddCardScreen> {
  File? selectedFile;

  final TextEditingController questionController = TextEditingController();
  final TextEditingController answerController = TextEditingController();
  final TextEditingController subjectController =
      TextEditingController(); // NEW

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FlashcardProvider>(context);

    return Scaffold(
      appBar: AppBar(title: Text('Add Cards')),
      body: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              controller: questionController,
              decoration: InputDecoration(labelText: 'Question'),
            ),
            SizedBox(height: 10),
            TextField(
              controller: answerController,
              decoration: InputDecoration(labelText: 'Answer'),
            ),
            SizedBox(height: 10),
            // New subject input (multi-line)
            TextField(
              controller: subjectController,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Paste your study subject Text Here ',
              ),
            ),
            SizedBox(height: 20),
            ElevatedButton(
              onPressed: () {
                provider.addFlashcard(
                  questionController.text,
                  answerController.text,
                );
                questionController.clear();
                answerController.clear();
              },
              child: Text('Add Card Manual'),
            ),
            ElevatedButton(
              onPressed: () {
                final subjectText = subjectController.text.trim();
                if (subjectText.isNotEmpty) {
                  provider.generateFlashcardsFromText(subjectText);
                  subjectController.clear();
                }
              },
              child: Text("Generate Flashcards from Text"),
            ),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.cyan),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  Text(
                    selectedFile == null
                        ? "No file selected"
                        : "Selected: ${selectedFile!.path.split('/').last}",
                  ),
                  SizedBox(height: 8),

                  ElevatedButton(
                    onPressed: () async {
                      final result = await FilePicker.platform.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: ['pdf', 'pptx'],
                      );

                      if (result != null) {
                        setState(() {
                          selectedFile = File(result.files.single.path!);
                        });
                      }
                    },
                    child: Text("Choose File"),
                  ),

                  SizedBox(height: 8),

                  ElevatedButton(
                    onPressed: selectedFile == null
                        ? null
                        : () {
                            provider.generateFlashcardsFromFile(selectedFile!);
                          },
                    child: Text("Generate Questions From File "),
                  ),
                ],
              ),
            ),

            SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: provider.flashcards.length,
                itemBuilder: (_, index) {
                  final card = provider.flashcards[index];
                  return ListTile(
                    title: Text(card.question),
                    subtitle: Text(card.answer),
                    trailing: Text(card.timeRemaining),
                    onLongPress: () => provider.deleteFlashcard(card),
                  );
                },
              ),
            ),
            SizedBox(height: 10),
            Text(
              "Long press a card to delete it",
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

// quiz screen ===================================================>>>>>
class QuizScreen extends StatefulWidget {
  @override
  _QuizScreenState createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  int index = 0;
  bool showAnswer = false;
  TextEditingController answerController = TextEditingController();
  String resultText = "";

  late List<Flashcard> quizCards; // <- local fixed list

  @override
  void initState() {
    super.initState();
    final provider = Provider.of<FlashcardProvider>(context, listen: false);
    quizCards = provider.dueCards.toList(); // freeze the cards for this quiz
  }

  @override
  Widget build(BuildContext context) {
    if (quizCards.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text("Quiz")),
        body: Center(child: Text("No cards available")),
      );
    }
    //final card = quizCards[index % quizCards.length]; // use fixed list

    if (index >= quizCards.length) {
      return Scaffold(
        appBar: AppBar(title: Text("Quiz Mode")),
        body: Center(child: Text("Quiz finished!")),
      );
    }

    final card = quizCards[index];


    return Scaffold(
      appBar: AppBar(title: Text("Quiz Mode")),
      body: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          children: [
            Text(card.question, style: TextStyle(fontSize: 22)),
            SizedBox(height: 20),

            TextField(
              controller: answerController,
              decoration: InputDecoration(labelText: "Your Answer"),
            ),

            SizedBox(height: 20),

            if (showAnswer)
              Text(
                "Correct Answer: ${card.answer}",
                style: TextStyle(color: Colors.greenAccent),
              ),

            SizedBox(height: 20),

            ElevatedButton(
              onPressed: () {
                final score = similarity(answerController.text, card.answer);

                if (score >= 0.85) {
                  resultText = " easy!";
                  card.applyRating('easy');
                } else if (score >= 0.65) {
                  resultText = " good!";
                  card.applyRating('good');
                } else if (score >= 0.35) {
                  resultText = " hard!";
                  card.applyRating('hard');
                } else {
                  resultText = " Not correct";
                  card.applyRating('again');
                }

                card.save();

                setState(() => showAnswer = true);
              },
              child: Text("Check Answer"),
            ),
            if (showAnswer) Text(resultText, style: TextStyle(fontSize: 18)),

            ElevatedButton(
              onPressed: () {
                setState(() {
                  index++;
                  showAnswer = false;
                  answerController.clear();
                });
              },
              child: Text("Next Question"),
            ),
          ],
        ),
      ),
    );
  }

  double similarity(String user, String correct) {
    user = user.toLowerCase();
    correct = correct.toLowerCase();

    final userWords = user.split(RegExp(r'\s+')).toSet();
    final correctWords = correct.split(RegExp(r'\s+')).toSet();

    final common = userWords.intersection(correctWords).length;

    if (correctWords.isEmpty) return 0;
    return common / correctWords.length;
  }
}
