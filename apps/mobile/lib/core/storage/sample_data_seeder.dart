import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../database/knowledge_repository.dart';
import '../database/mistake_repository.dart';
import '../database/question_bank_repository.dart';
import '../review/recommendation_scorer.dart';

/// Seeds realistic multi-stage / multi-subject data so users can immediately
/// experience middle school math, high school physics, and college final-exam
/// outline review without manually typing everything first.
class SampleDataSeeder {
  SampleDataSeeder({
    required this.db,
    required this.mistakes,
    required this.knowledge,
    required this.bank,
  });

  final AppDatabase db;
  final MistakeRepository mistakes;
  final KnowledgeRepository knowledge;
  final QuestionBankRepository bank;

  Future<bool> hasAnyData() async {
    final m = await mistakes.search();
    final c = await knowledge.coverage();
    return m.isNotEmpty || c.isNotEmpty;
  }

  Future<void> clearAllData() async {
    await db.transaction(() async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      try {
        await db.delete(db.practiceAttempts).go();
        await db.delete(db.practiceSessions).go();
        await db.delete(db.questionTags).go();
        await db.delete(db.questions).go();
        await db.delete(db.importBatches).go();
        await db.delete(db.mistakeTags).go();
        await db.delete(db.mistakes).go();
        await db.delete(db.knowledgeTags).go();
        await db.delete(db.studyMaterials).go();
        await db.delete(db.achievements).go();
      } finally {
        await db.customStatement('PRAGMA foreign_keys = ON');
      }
      await db.seedDefaultAchievements();
    });
  }

  Future<int> seedDemoData() async {
    final existingCourses = await knowledge.coverage();
    if (existingCourses.any(
      (c) => c.material.title == '高等数学（上）期末冲刺重点',
    )) {
      return 0;
    }
    final now = DateTime.now().toUtc();
    var createdItems = 0;

    // 1. University Course 1: 高等数学（上）期末重点
    final calcMaterial = await knowledge.createMaterial(
      StudyMaterialsCompanion.insert(
        stage: 'university',
        subject: '高等数学上',
        title: '高等数学（上）期末冲刺重点',
        sourceType: 'markdown',
        rawContent: const Value(
          '# 第一章 极限与连续\n- 洛必达法则\n- 泰勒公式展开\n# 第二章 微分中值定理\n- 拉格朗日中值定理\n# 第三章 一元函数积分学\n- 变上限积分求导\n- 分部积分法',
        ),
        examDate: Value(now.add(const Duration(days: 12))),
      ),
    );

    final lhopital = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(calcMaterial.id),
        stage: 'university',
        subject: '高等数学上',
        name: '洛必达法则',
        normalizedName: '洛必达法则',
        summary: const Value(
          r'''适用于 $\frac{0}{0}$ 或 $\frac{\infty}{\infty}$ 未定式极限：

$$\lim_{x \to a}\frac{f(x)}{g(x)} = \lim_{x \to a}\frac{f'(x)}{g'(x)}$$

**易错提醒**：使用前必须检查是否为未定式；若化简过程中能先用等价无穷小替换（乘除因子），计算会快很多。''',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(85),
        nextReviewAt: Value(now.add(const Duration(days: 3))),
      ),
    );

    final taylor = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(calcMaterial.id),
        stage: 'university',
        subject: '高等数学上',
        name: '泰勒展开求极限',
        normalizedName: '泰勒展开求极限',
        summary: const Value(
          r'''常见麦克劳林展开（$x \to 0$）：
- $\sin x = x - \frac{x^3}{6} + o(x^3)$
- $\cos x = 1 - \frac{x^2}{2} + \frac{x^4}{24} + o(x^4)$
- $e^x = 1 + x + \frac{x^2}{2} + \frac{x^3}{6} + o(x^3)$
- $\ln(1+x) = x - \frac{x^2}{2} + \frac{x^3}{3} + o(x^3)$

**口诀**：加减消项用泰勒，展开到上下同阶即可！''',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(35),
        nextReviewAt: Value(now.subtract(const Duration(hours: 2))),
      ),
    );

    final integralDeriv = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(calcMaterial.id),
        stage: 'university',
        subject: '高等数学上',
        name: '变上限积分求导',
        normalizedName: '变上限积分求导',
        summary: const Value(
          r'''设 $\Phi(x) = \int_{\varphi_1(x)}^{\varphi_2(x)} f(t)\,dt$，若 $f$ 连续且上下限可导，则：

$$\Phi'(x) = f(\varphi_2(x))\varphi_2'(x) - f(\varphi_1(x))\varphi_1'(x)$$

**高频考法**：常与洛必达法则结合考 $\frac{0}{0}$ 极限，注意被积函数里若含 $x$ 需先换元提出。''',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(50),
        nextReviewAt: Value(now.subtract(const Duration(hours: 1))),
      ),
    );

    final byParts = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(calcMaterial.id),
        stage: 'university',
        subject: '高等数学上',
        name: '分部积分法',
        normalizedName: '分部积分法',
        summary: const Value(
          r'''公式：$\int u\,dv = uv - \int v\,du$。

凑微分顺序口诀：**反对幂指三**（反三角、对数留作 $u$，三角、指数优先凑进 $dv$）。''',
        ),
        examWeight: const Value(2),
        masteryScore: const Value(90),
        nextReviewAt: Value(now.add(const Duration(days: 5))),
      ),
    );

    // 2. University Course 2: 数据结构期末重点
    final dsMaterial = await knowledge.createMaterial(
      StudyMaterialsCompanion.insert(
        stage: 'university',
        subject: '数据结构',
        title: '数据结构期末核心概念与算法',
        sourceType: 'paste_text',
        rawContent: const Value(
          '1. Dijkstra 最短路径算法（适用范围与复杂度）\n2. 快速排序与归并排序对比\n3. B+ 树与数据库索引原理\n4. 拓扑排序与关键路径',
        ),
        examDate: Value(now.add(const Duration(days: 16))),
      ),
    );

    final dijkstra = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(dsMaterial.id),
        stage: 'university',
        subject: '数据结构',
        name: 'Dijkstra 最短路径',
        normalizedName: 'dijkstra最短路径',
        summary: const Value(
          r'''求**非负权图**单源最短路径的贪心算法。
- 朴素邻接矩阵实现：$O(V^2)$
- 最小堆 + 邻接表实现：$O((V + E)\log V)$
- **致命坑点**：存在**负权边**时不能保证正确，需改用 Bellman-Ford 或 SPFA。''',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(40),
        nextReviewAt: Value(now.subtract(const Duration(hours: 3))),
      ),
    );

    final sorting = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(dsMaterial.id),
        stage: 'university',
        subject: '数据结构',
        name: '快排与归并排序对比',
        normalizedName: '快排与归并排序对比',
        summary: const Value(
          r'''- **快速排序**：平均 $O(n\log n)$，最坏（基本有序时）$O(n^2)$，空间 $O(\log n)$，**不稳定**。
- **归并排序**：最好/平均/最坏均为 $O(n\log n)$，需要 $O(n)$ 辅助空间，**稳定**，适合外部排序。''',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(82),
        nextReviewAt: Value(now.add(const Duration(days: 4))),
      ),
    );

    final bplus = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(dsMaterial.id),
        stage: 'university',
        subject: '数据结构',
        name: 'B+ 树索引特性',
        normalizedName: 'b+树索引特性',
        summary: const Value(
          '- 非叶子节点只存索引键不存记录，单页扇出更大、树更矮，减少磁盘 I/O。\n'
          '- 所有数据记录都在叶子节点，且叶子节点按关键字有序并用**链表**相连，非常适合范围查询。',
        ),
        examWeight: const Value(2),
        masteryScore: const Value(25),
        nextReviewAt: Value(now.subtract(const Duration(minutes: 30))),
      ),
    );

    // 3. Middle School Math & High School Physics tags
    final quadratic = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        stage: 'junior_high',
        subject: 'math',
        name: '二次函数最值与配方法',
        normalizedName: '二次函数最值与配方法',
        summary: const Value(
          r'一般式 $y = ax^2 + bx + c$ 化顶点式 $y = a(x - h)^2 + k$，对称轴 $x = -\frac{b}{2a}$。区间求最值务必先判断对称轴是否在给定区间内！',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(30),
        nextReviewAt: Value(now.subtract(const Duration(hours: 4))),
      ),
    );

    final vieta = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        stage: 'junior_high',
        subject: 'math',
        name: '一元二次方程韦达定理',
        normalizedName: '一元二次方程韦达定理',
        summary: const Value(
          r'方程 $ax^2 + bx + c = 0$（$a \neq 0$）有实根时（$\Delta = b^2 - 4ac \ge 0$），满足 $x_1 + x_2 = -\frac{b}{a}$，$x_1 x_2 = \frac{c}{a}$。',
        ),
        examWeight: const Value(2),
        masteryScore: const Value(80),
        nextReviewAt: Value(now.add(const Duration(days: 2))),
      ),
    );

    final newton = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        stage: 'senior_high',
        subject: 'physics',
        name: '牛顿第二定律斜面模型',
        normalizedName: '牛顿第二定律斜面模型',
        summary: const Value(
          r'正交分解沿斜面与垂直斜面方向：$mg\sin\theta - \mu mg\cos\theta = ma$，即 $a = g(\sin\theta - \mu\cos\theta)$。注意判断物体上滑还是下滑，摩擦力方向会反转！',
        ),
        examWeight: const Value(3),
        masteryScore: const Value(45),
        nextReviewAt: Value(now.subtract(const Duration(hours: 1))),
      ),
    );

    // 4. Mistakes across junior_high, senior_high, and university
    final m1 = await mistakes.create(
      MistakesCompanion.insert(
        stage: 'junior_high',
        subject: 'math',
        chapterNote: const Value('九年级上·二次函数'),
        questionType: 'single_choice',
        difficulty: 3,
        stem: r'已知二次函数 $y = x^2 - 4x + 5$ 在区间 $[0, 3]$ 上的最小值与最大值分别是多少？',
        optionsJson: Value(
          jsonEncode([
            r'最小值 $1$，最大值 $5$',
            r'最小值 $2$，最大值 $5$',
            r'最小值 $1$，最大值 $2$',
            r'最小值 $0$，最大值 $5$',
          ]),
        ),
        answer: const Value('A'),
        analysis: const Value(
          r'''配方得 $y = (x - 2)^2 + 1$，对称轴为 $x = 2 \in [0, 3]$。
- 当 $x = 2$ 时取得最小值 $y_{\min} = 1$；
- 比较区间端点：$f(0) = 5$，$f(3) = 2$，故最大值为 $5$。选 **A**。''',
        ),
        errorReasonType: const Value('concept'),
        errorNote: const Value('直接代了端点 0 和 3，忘记对称轴 x=2 落在区间里面！'),
        masteryScore: const Value(30),
        nextReviewAt: Value(now.subtract(const Duration(hours: 2))),
        source: const Value('camera'),
      ),
      tagIds: {quadratic.id},
    );
    createdItems++;

    final m2 = await mistakes.create(
      MistakesCompanion.insert(
        stage: 'junior_high',
        subject: 'math',
        chapterNote: const Value('九年级上·一元二次方程'),
        questionType: 'short_answer',
        difficulty: 3,
        stem:
            r'已知关于 $x$ 的方程 $x^2 - (2k + 1)x + k^2 = 0$ 有两个实数根 $x_1, x_2$，且满足 $x_1^2 + x_2^2 = 17$，求实数 $k$ 的值。',
        answer: const Value(r'$k = 2$'),
        analysis: const Value(
          r'''由韦达定理：$x_1 + x_2 = 2k + 1$，$x_1 x_2 = k^2$。
则 $x_1^2 + x_2^2 = (x_1 + x_2)^2 - 2x_1 x_2 = (2k+1)^2 - 2k^2 = 2k^2 + 4k + 1 = 17$，
解得 $k = 2$ 或 $k = -4$。
检验判别式 $\Delta = (2k+1)^2 - 4k^2 = 4k + 1 \ge 0 \Rightarrow k \ge -\frac{1}{4}$，
故舍去 $k = -4$，最终 **$k = 2$**。''',
        ),
        errorReasonType: const Value('reading'),
        errorNote: const Value('每次用完韦达定理都忘记检验判别式 Δ ≥ 0，把增根 -4 留下来了！'),
        masteryScore: const Value(80),
        nextReviewAt: Value(now.add(const Duration(days: 2))),
        source: const Value('manual'),
      ),
      tagIds: {vieta.id},
    );
    createdItems++;

    final m3 = await mistakes.create(
      MistakesCompanion.insert(
        stage: 'senior_high',
        subject: 'physics',
        chapterNote: const Value('必修一·牛顿运动定律'),
        questionType: 'single_choice',
        difficulty: 3,
        stem:
            r'质量为 $m$ 的物块以初速度 $v_0$ 冲上倾角为 $30^\circ$ 的粗糙固定斜面，动摩擦因数为 $\mu = \frac{\sqrt{3}}{6}$，重力加速度为 $g$。物块上滑过程中的加速度大小为多少？',
        optionsJson: Value(
          jsonEncode([
            r'$\frac{1}{4}g$',
            r'$\frac{1}{2}g$',
            r'$\frac{3}{4}g$',
            r'$g$',
          ]),
        ),
        answer: const Value('C'),
        analysis: const Value(
          r'''物块**上滑**时，滑动摩擦力方向沿斜面向下，与重力沿斜面向下的分力同向：

$$a = g(\sin 30^\circ + \mu\cos 30^\circ) = g\left(\frac{1}{2} + \frac{\sqrt{3}}{6}\cdot\frac{\sqrt{3}}{2}\right) = \frac{3}{4}g$$

选 **C**。''',
        ),
        errorReasonType: const Value('concept'),
        errorNote: const Value('把上滑当成下滑用了减号，算成了 g/4。'),
        masteryScore: const Value(40),
        nextReviewAt: Value(now.subtract(const Duration(hours: 1))),
        source: const Value('camera'),
      ),
      tagIds: {newton.id},
    );
    createdItems++;

    final m4 = await mistakes.create(
      MistakesCompanion.insert(
        stage: 'university',
        subject: '高等数学上',
        chapterNote: const Value('期末刷题·极限计算'),
        questionType: 'short_answer',
        difficulty: 4,
        stem: r'''求极限：$$\lim_{x \to 0} \frac{\sin x - x\cos x}{x^3}$$''',
        answer: const Value(r'$\frac{1}{3}$'),
        analysis: const Value(
          r'''使用泰勒展开至 $x^3$ 项：
- $\sin x = x - \frac{x^3}{6} + o(x^3)$
- $x\cos x = x\left(1 - \frac{x^2}{2} + o(x^2)\right) = x - \frac{x^3}{2} + o(x^3)$

相减得分子 $= \left(-\frac{1}{6} + \frac{1}{2}\right)x^3 + o(x^3) = \frac{1}{3}x^3 + o(x^3)$，故原极限 $= \frac{1}{3}$。''',
        ),
        errorReasonType: const Value('calculation'),
        errorNote: const Value('分子直接用 sin x ~ x 替换导致 0/x^3，加减法不能随便用一阶等价无穷小！'),
        masteryScore: const Value(25),
        nextReviewAt: Value(now.subtract(const Duration(hours: 3))),
        source: const Value('camera'),
      ),
      tagIds: {taylor.id, lhopital.id},
    );
    createdItems++;

    await mistakes.create(
      MistakesCompanion.insert(
        stage: 'university',
        subject: '数据结构',
        chapterNote: const Value('期末自测错题·图论'),
        questionType: 'judge',
        difficulty: 2,
        stem: '判断正误：在存在负权边但不含负权回路的有向图中，Dijkstra 算法依然一定能求出正确的单源最短路径。',
        answer: const Value('false'),
        analysis: const Value(
          '**错误**。Dijkstra 算法每次从未确定集合中选出当前距离最小的顶点并认为其最短路已最终确定；若存在负权边，后续路径可能通过负权边变得更短，从而破坏贪心前提。',
        ),
        errorReasonType: const Value('knowledge_gap'),
        errorNote: const Value('混淆了“不含负权回路”和“不含负权边”，Bellman-Ford 才支持负权边。'),
        masteryScore: const Value(35),
        nextReviewAt: Value(now.subtract(const Duration(minutes: 45))),
        source: const Value('knowledge_quiz'),
      ),
      tagIds: {dijkstra.id},
    );
    createdItems++;

    // 5. Seed imported question bank + cached AI variants for instant similar-drill demo
    await bank.importBatch(
      fileName: '精选数理化与期末基础题库.json',
      format: 'json',
      entries: [
        BankEntry(
          QuestionsCompanion.insert(
            sourceType: QuestionOrigin.imported.wire,
            stage: 'junior_high',
            subject: 'math',
            questionType: 'single_choice',
            difficulty: 3,
            stem: r'二次函数 $y = -x^2 + 2x + 3$ 在区间 $[-1, 2]$ 上的最大值和最小值分别是？',
            optionsJson: Value(
              jsonEncode([
                r'最大值 $4$，最小值 $0$',
                r'最大值 $3$，最小值 $0$',
                r'最大值 $4$，最小值 $3$',
                r'最大值 $5$，最小值 $0$',
              ]),
            ),
            answer: const Value('A'),
            analysis: const Value(
              r'配方得 $y = -(x - 1)^2 + 4$，开口向下，对称轴 $x = 1 \in [-1, 2]$。当 $x = 1$ 时取最大值 $4$；端点 $f(-1) = 0, f(2) = 3$，最小值为 $0$。选 **A**。',
            ),
          ),
          tagIds: {quadratic.id},
        ),
        BankEntry(
          QuestionsCompanion.insert(
            sourceType: QuestionOrigin.imported.wire,
            stage: 'senior_high',
            subject: 'physics',
            questionType: 'single_choice',
            difficulty: 3,
            stem:
                r'一物体沿倾角 $37^\circ$ 的粗糙斜面由静止下滑，已知 $\sin 37^\circ = 0.6, \cos 37^\circ = 0.8$，动摩擦因数 $\mu = 0.25$，$g = 10\,\text{m/s}^2$，求下滑加速度大小。',
            optionsJson: Value(
              jsonEncode([
                r'$2\,\text{m/s}^2$',
                r'$4\,\text{m/s}^2$',
                r'$6\,\text{m/s}^2$',
                r'$8\,\text{m/s}^2$',
              ]),
            ),
            answer: const Value('B'),
            analysis: const Value(
              r'下滑时摩擦力沿斜面向上：$a = g(\sin 37^\circ - \mu\cos 37^\circ) = 10\times(0.6 - 0.25\times 0.8) = 4\,\text{m/s}^2$。选 **B**。',
            ),
          ),
          tagIds: {newton.id},
        ),
        BankEntry(
          QuestionsCompanion.insert(
            sourceType: QuestionOrigin.imported.wire,
            stage: 'university',
            subject: '高等数学上',
            questionType: 'single_choice',
            difficulty: 3,
            stem: r'计算极限 $\lim_{x \to 0} \frac{e^x - 1 - x}{x^2}$ 的值为：',
            optionsJson: Value(
              jsonEncode([r'$0$', r'$\frac{1}{2}$', r'$1$', r'$2$']),
            ),
            answer: const Value('B'),
            analysis: const Value(
              r'由泰勒展开 $e^x = 1 + x + \frac{x^2}{2} + o(x^2)$，分子为 $\frac{x^2}{2} + o(x^2)$，除以 $x^2$ 得极限为 $\frac{1}{2}$。选 **B**。',
            ),
          ),
          tagIds: {taylor.id, lhopital.id},
        ),
        BankEntry(
          QuestionsCompanion.insert(
            sourceType: QuestionOrigin.imported.wire,
            stage: 'university',
            subject: '数据结构',
            questionType: 'single_choice',
            difficulty: 2,
            stem: '下列关于快速排序与归并排序的说法，正确的是哪一项？',
            optionsJson: Value(
              jsonEncode([
                '快速排序是稳定排序，归并排序不稳定',
                r'快速排序在任何情况下时间复杂度都是 $O(n\log n)$',
                r'归并排序最坏时间复杂度为 $O(n\log n)$ 且是稳定排序',
                '归并排序不需要额外辅助空间',
              ]),
            ),
            answer: const Value('C'),
            analysis: const Value(
              r'归并排序最好、平均、最坏时间复杂度均为 $O(n\log n)$，稳定，但需要 $O(n)$ 辅助空间；快排最坏为 $O(n^2)$ 且不稳定。选 **C**。',
            ),
          ),
          tagIds: {sorting.id},
        ),
        BankEntry(
          QuestionsCompanion.insert(
            sourceType: QuestionOrigin.imported.wire,
            stage: 'university',
            subject: '数据结构',
            questionType: 'single_choice',
            difficulty: 3,
            stem: r'使用最小堆与邻接表实现 Dijkstra 算法求解含 $V$ 个顶点、$E$ 条非负权边的有向图单源最短路径，时间复杂度为：',
            optionsJson: Value(
              jsonEncode([
                r'$O(V + E)$',
                r'$O((V + E)\log V)$',
                r'$O(V^2 \log V)$',
                r'$O(VE)$',
              ]),
            ),
            answer: const Value('B'),
            analysis: const Value(
              r'每个顶点出堆一次、每条边至多触发一次松弛入堆/降键操作，总体时间复杂度为 $O((V + E)\log V)$。选 **B**。',
            ),
          ),
          tagIds: {dijkstra.id},
        ),
      ],
    );

    // 6. Add 2 cached AI variants linked to m1 and integralDeriv
    await bank.add(
      BankEntry(
        QuestionsCompanion.insert(
          sourceType: QuestionOrigin.aiVariant.wire,
          sourceMistakeId: Value(m1.id),
          stage: 'junior_high',
          subject: 'math',
          questionType: 'single_choice',
          difficulty: 3,
          stem: r'已知抛物线 $y = 2x^2 - 8x + 9$ 在区间 $[1, 4]$ 上，其最小值与最大值之差为多少？',
          optionsJson: Value(
            jsonEncode([r'$4$', r'$6$', r'$8$', r'$10$']),
          ),
          answer: const Value('C'),
          analysis: const Value(
            r'配方得 $y = 2(x - 2)^2 + 1$，对称轴 $x = 2 \in [1, 4]$。最小值 $f(2) = 1$，端点 $f(1) = 3, f(4) = 9$，最大值 $9$，差为 $9 - 1 = 8$。选 **C**。',
          ),
          aiModelUsed: const Value('deepseek-flash'),
        ),
        tagIds: {quadratic.id},
      ),
    );

    await bank.add(
      BankEntry(
        QuestionsCompanion.insert(
          sourceType: QuestionOrigin.aiFromKnowledge.wire,
          sourceTagId: Value(integralDeriv.id),
          stage: 'university',
          subject: '高等数学上',
          questionType: 'short_answer',
          difficulty: 3,
          stem: r"设 $F(x) = \int_0^{x^2} \cos(t^2)\,dt$，求导数 $F'(x)$。",
          answer: const Value(r'$2x\cos(x^4)$'),
          analysis: const Value(
            r'''由变上限积分求导与复合函数链式法则：
$F'(x) = \cos((x^2)^2) \cdot (x^2)' = 2x\cos(x^4)$。''',
          ),
          aiModelUsed: const Value('deepseek-flash'),
        ),
        tagIds: {integralDeriv.id},
      ),
    );

    if (m2.id.isNotEmpty &&
        m3.id.isNotEmpty &&
        m4.id.isNotEmpty &&
        byParts.id.isNotEmpty &&
        bplus.id.isNotEmpty) {
      return createdItems;
    }
    return createdItems;
  }
}
