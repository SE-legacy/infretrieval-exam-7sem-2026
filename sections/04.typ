== Контекст
Здесь могу отослать разве что к #link("lucene.apache.org")[официальной документации Lucene] (кликабельно)
== Разбор

=== Библиотека Lucene

/ Apache Lucene: --- библиотека полнотекстового поиска на Java, лежащая в основе Solr и Elasticsearch. Она предоставляет компоненты индексирования и поиска. Поддерживает поиск по полям, разные типы запросов, ранжирование, сортировку и инкрементальное пополнение индекса.

=== Lucene основные концепции

/ Document: --- набор полей (*Field*); имена полей неуникальны, это позволяет хранить множество значений. *Term* --- обработанный токен вместе с именем поля: `body:car`, `title:car`. Каждому документу при индексировании назначается внутренний числовой `docId`, он может измениться, поэтому, если нужен постоянный прикладной идентификатор, его хранят отдельным полем.

/ Directory: задаёт размещение индекса: например, `FSDirectory`, `SimpleFSDirectory`, `NIOFSDirectory`, `MMapDirectory`, `RAMDirectory`. Упрощённо индекс включает обратный индекс и хранилище сохранённых полей, также есть отдельный набор значений полей для сортировки и фасетов.

```java
try (Directory directory = new ByteBuffersDirectory();
     var analyzer = new StandardAnalyzer()) {

    var doc = new Document();
    doc.add(new StringField("tag", "java", Field.Store.NO));
    doc.add(new StringField("tag", "lucene", Field.Store.NO));

    try (var writer = new IndexWriter(directory, new IndexWriterConfig(analyzer))) {
        writer.addDocument(doc);
    }

    try (var reader = DirectoryReader.open(directory)) {
        var searcher = new IndexSearcher(reader);
        var query = new TermQuery(new Term("tag", "lucene"));
        System.out.println(searcher.count(query)); // 1
    }
}
```

=== Типы полей

У поля различаются независимые свойства: *Indexed* — по нему строится индекс и можно искать; *Stored* — исходное значение извлекается для показа; *Tokenized* — значение разбивается и обрабатывается анализатором. Поэтому сохранённый заголовок не обязательно доступен для поиска, а индексируемое несохранённое поле не обязательно можно показать. `IndexOptions` уточняет состав обратного индекса: `NONE`, `DOCS`, затем `DOCS_AND_FREQS`, `DOCS_AND_FREQS_AND_POSITIONS`, `DOCS_AND_FREQS_AND_POSITIONS_AND_OFFSETS` — документы, частоты, позиции и смещения соответственно. Позиции важны, в частности, для поиска фраз.

*DocValues* — отдельное прямое представление `docId → value` для сортировки/фасетов, не замена *Stored* или *Indexed*. В лекции приведены `NUMERIC`, `BINARY`, `SORTED`. Одно логическое значение можно добавить в нескольких представлениях: `SortedDocValuesField("title", BytesRef(title))` для сортировки и `StoredField("title", title)` для вывода; ни одно из них в показанном примере не делает заголовок полнотекстовым полем.

```java
try (var directory = new ByteBuffersDirectory();
     var analyzer = new StandardAnalyzer()) {

    String title = "Car Maintenance";
    var doc = new Document();

    // Токены и их позиции для поиска фраз (DOCS_AND_FREQS_AND_POSITIONS).
    doc.add(new TextField("title", title, Field.Store.NO));
    doc.add(new StoredField("title", title));                           // вывод
    doc.add(new SortedDocValuesField("title", new BytesRef(title)));    // сортировка

    try (var writer = new IndexWriter(directory, new IndexWriterConfig(analyzer))) {
        writer.addDocument(doc);
    }

    try (var reader = DirectoryReader.open(directory)) {
        var searcher = new IndexSearcher(reader);
        var query = new PhraseQuery("title", "car", "maintenance");
        var sort = new Sort(new SortField("title", SortField.Type.STRING));

        for (var hit : searcher.search(query, 10, sort).scoreDocs) {
            System.out.println(reader.storedFields().document(hit.doc).get("title"));
            // Car Maintenance
        }
    }
}
```

=== Создание индекса

Выбирают `Directory` и `Analyzer`, создают `IndexWriterConfig(analyzer)` и `IndexWriter(directory, config)`, затем добавляют документы через `writer.addDocument(document)` и закрывают writer. Анализатор преобразует индексируемый текст в термы, сохранённые поля записываются для последующего чтения; индекс можно пополнять новыми документами. В примере используются `MMapDirectory` и `StandardAnalyzer`.

#figure(
  image("../figures/04/index-build.png", width: 70%),
  caption: [Создание индекса и добавление документа (лекция 3, слайд 25).],
)

=== Создание документа

`Document()` создаёт пустой документ; `document.add(...)` добавляет поля. На слайде заголовок записан как `SortedDocValuesField("title", BytesRef(title))` и `StoredField("title", title)`, тело — как `TextField("body", body, Field.Store.YES)`. Повторение имени `title` допустимо: это разные назначения одного значения. `body` индексируется как текст и сохраняется; `title` здесь можно сортировать и выводить, но отдельного текстового поля для поиска по заголовку в примере нет. Для собственного стабильного ID также добавляют отдельное поле, а не полагаются на `docId`.

=== Управление индексом

*IndexWriter* изменяет индекс: `addDocument(document)` добавляет запись, `writer.deleteDocuments(term)` удаляет документы по терму указанного поля (слайд 31). *DirectoryReader.open(directory)* открывает индекс для чтения, *IndexSearcher(reader)* выполняет `searcher.search(query, 10)`; по `scoreDocs` получают совпавшие документы через `searcher.doc(scoreDoc.doc)`. `10` — ограничение числа запрашиваемых результатов в примере, `scoreDoc.doc` — внутренний ID найденного документа. При `search(query, 10, sort)` порядок задаётся объектом `Sort`, а значения сортируемого поля готовятся через DocValues. Reader/Searcher читают, Writer изменяет: это разные роли.

#figure(
  image("../figures/04/search-flow.png", width: 70%),
  caption: [Поиск и получение документов (лекция 3, слайд 26).],
)

=== Индексация документа - analyzer, tokenizer, token filter

*Analyzer* формирует поток термов: *tokenizer* выделяет токены из текста, *token filters* меняют или удаляют их. Схема лекции: `StandardAnalyzer = StandardTokenizer + LowercaseFilter + StopFilter`. `StandardTokenizer` делит текст на слова; `KeywordTokenizer` оставляет всё значение одним токеном; `PatternTokenizer` использует регулярное выражение. `LowerCaseFilter` приводит к нижнему регистру, `StopFilter` убирает стоп-слова, `EnglishMinimalStemFilter` выполняет стемминг, `NGramTokenFilter` образует n-граммы. Порядок операций влияет на итоговые термы.

#figure(
  image("../figures/04/analyzer-solr.png", width: 70%),
  caption: [Цепочка токенизатора и фильтров в примере Solr (лекция 3, слайд 21).],
)

При построении запроса обработку текста согласуют с обработкой индексированного поля: иначе исходно похожие строки могут превратиться в несовпадающие термы. Изображённый XML — пример настройки цепочки в Solr, а не вызов API Lucene и не точный состав `StandardAnalyzer`.

=== Запросы

`Query` задаёт условие отбора документов, которое передают `IndexSearcher`. Запросы различаются по смыслу: наличие терма, логическая комбинация условий, текстовый или числовой диапазон, неточное совпадение, фраза, регулярное выражение. Требуемые возможности зависят от индекса: поиск терма — от индексирования поля, поиск последовательности слов — от позиций. *Отбор* документов, *ранжирование* совпадений и *сортировка* по значению поля — разные операции; для последней нужны DocValues. Подсветка фрагмента относится к показу найденного результата, а не к условию поиска.

=== TermQuery, BooleanQuery и т.д.

`TermQuery(Term("body", "running"))` ищет *готовый терм* в поле `body`, без автоматического анализа произвольной строки запроса. В примере два документа с `running` дают два совпадения. `BooleanQuery.Builder()` объединяет запросы; две части `TermQuery` по `body` для `singapore` и `car` с `BooleanClause.Occur.MUST` требуют наличия *обоих* термов, поэтому в примере совпадает один документ. Если после анализа документа получился другой терм, буквальный `TermQuery` его не найдёт.

#figure(
  image("../figures/04/boolean-query.png", width: 70%),
  caption: [Два обязательных условия в BooleanQuery (лекция 3, слайд 30).],
)

`TermRangeQuery` ищет диапазон текстовых термов, `IntPoint.newRangeQuery` — числовой диапазон; `FuzzyQuery` допускает неточное соответствие, `PhraseQuery` ищет последовательность слов, `RegexQuery` — совпадение с регулярным выражением. Текстовый и числовой диапазоны не взаимозаменяемы.

=== Язык запросов

Запрос можно сконструировать явно как объект `Query` или получить из пользовательской строки: `QueryParser(fieldName, analyzer).parse(queryStr)`. `fieldName` — поле для разбора, `analyzer` согласует обработку ввода с индексированием. Полученный объект `Query` затем передают в тот же поиск через `IndexSearcher`; парсер не заменяет индекс и не выполняет поиск сам.

#figure(
  image("../figures/04/query-parser.png", width: 70%),
  caption: [Разбор строкового запроса (лекция 3, слайд 28).],
)
