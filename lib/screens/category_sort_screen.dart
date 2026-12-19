import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';

/// Represents a specific shape/mold type for the category item.
enum ItemMoldShape {
  rectBullet,     // Lipstick
  circlePan,      // Compact powder, macaron
  slenderBrush,   // Makeup brush, pen
  pedestalBottle, // Perfume bottle
  star,           // Sugar star, star pin
  hexagon,        // Gem jelly
  longBar,        // Wafer stick, ruler
  triangle,       // Drafting set triangle
}

/// A specific item to be sorted into a category compartment.
class CategoryItem {
  final String id;
  final String name;
  final String categoryId;
  final String categoryName;
  final ItemMoldShape shape;
  final Size size;
  final Color primaryColor;
  final Color secondaryColor;
  final String iconEmoji;
  final String funDetail;

  // Placement state
  bool isPlaced;
  Offset currentPos;
  final Offset targetPos;
  double deviationPercent;

  CategoryItem({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.categoryName,
    required this.shape,
    required this.size,
    required this.primaryColor,
    required this.secondaryColor,
    required this.iconEmoji,
    required this.funDetail,
    required this.targetPos,
    this.isPlaced = false,
    Offset? initialPos,
    this.deviationPercent = 100.0,
  }) : currentPos = initialPos ?? Offset.zero;

  CategoryItem clone() {
    return CategoryItem(
      id: id,
      name: name,
      categoryId: categoryId,
      categoryName: categoryName,
      shape: shape,
      size: size,
      primaryColor: primaryColor,
      secondaryColor: secondaryColor,
      iconEmoji: iconEmoji,
      funDetail: funDetail,
      targetPos: targetPos,
      isPlaced: isPlaced,
      initialPos: currentPos,
      deviationPercent: deviationPercent,
    );
  }
}

/// A compartment bin inside the organizer.
class CategoryCompartment {
  final String id;
  final String title;
  final String emoji;
  final Rect bounds;
  final Color accentColor;
  final String hint;

  const CategoryCompartment({
    required this.id,
    required this.title,
    required this.emoji,
    required this.bounds,
    required this.accentColor,
    required this.hint,
  });
}

/// A full organizing scenario.
class CategoryScenario {
  final String id;
  final String title;
  final String subtitle;
  final String icon;
  final Color themeColor;
  final Size boardSize;
  final List<CategoryCompartment> compartments;
  final List<CategoryItem> items;

  CategoryScenario({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.themeColor,
    required this.boardSize,
    required this.compartments,
    required this.items,
  });
}

class CategorySortScreen extends StatefulWidget {
  const CategorySortScreen({super.key});

  @override
  State<CategorySortScreen> createState() => _CategorySortScreenState();
}

class _CategorySortScreenState extends State<CategorySortScreen> {
  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();
  final TransformationController _zoomController = TransformationController();
  final ScrollController _sideScrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();

  int _currentScenarioIdx = 0;
  late List<CategoryScenario> _scenarios;
  late CategoryScenario _activeScenario;
  late List<CategoryItem> _currentItems;

  String? _selectedItemId;
  String? _feedbackMessage;
  bool _isFeedbackError = false;
  bool _isSidePanelOpen = true;
  bool _showGhostMolds = true;
  bool _isCompleted = false;

  @override
  void initState() {
    super.initState();
    _initScenarios();
    _loadScenario(0);
  }

  @override
  void dispose() {
    _zoomController.dispose();
    _sideScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _initScenarios() {
    _scenarios = [
      // 1. Chic Vanity & Cosmetic Organizer
      CategoryScenario(
        id: "vanity",
        title: "Chic Vanity Organizer",
        subtitle: "Arrange Lipsticks, Powders, Brushes & Fragrances into molded acrylic slots",
        icon: "💄",
        themeColor: const Color(0xFFFF70A6),
        boardSize: const Size(560, 420),
        compartments: const [
          CategoryCompartment(
            id: "lipsticks",
            title: "Lipstick Wells",
            emoji: "💋",
            bounds: Rect.fromLTWH(20, 20, 240, 175),
            accentColor: Color(0xFFFF0055),
            hint: "4 Bullet Wells (Dark to Light)",
          ),
          CategoryCompartment(
            id: "powders",
            title: "Compact Pans",
            emoji: "🪞",
            bounds: Rect.fromLTWH(280, 20, 260, 175),
            accentColor: Color(0xFFFF9770),
            hint: "3 Recessed Circular Pans",
          ),
          CategoryCompartment(
            id: "brushes",
            title: "Brush Troughs",
            emoji: "🖌️",
            bounds: Rect.fromLTWH(20, 215, 240, 185),
            accentColor: Color(0xFF70D6FF),
            hint: "3 Ergonomic Slim Channels",
          ),
          CategoryCompartment(
            id: "fragrance",
            title: "Crystal Pedestals",
            emoji: "🧴",
            bounds: Rect.fromLTWH(280, 215, 260, 185),
            accentColor: Color(0xFF9D4EDD),
            hint: "2 Polished Pedestal Wells",
          ),
        ],
        items: [
          // Lipsticks (4 items)
          CategoryItem(
            id: "lip_ruby",
            name: "Ruby Velvet Matte",
            categoryId: "lipsticks",
            categoryName: "Lipstick Wells",
            shape: ItemMoldShape.rectBullet,
            size: const Size(40, 110),
            primaryColor: const Color(0xFFC9184A),
            secondaryColor: const Color(0xFFFFD166),
            iconEmoji: "💄",
            funDetail: "Rich Scarlet Red with Gold Collar",
            targetPos: const Offset(36, 50),
          ),
          CategoryItem(
            id: "lip_berry",
            name: "Berry Glaze Tint",
            categoryId: "lipsticks",
            categoryName: "Lipstick Wells",
            shape: ItemMoldShape.rectBullet,
            size: const Size(40, 110),
            primaryColor: const Color(0xFF800F2F),
            secondaryColor: const Color(0xFFFFD166),
            iconEmoji: "💄",
            funDetail: "Deep Plum with Satin Finish",
            targetPos: const Offset(90, 50),
          ),
          CategoryItem(
            id: "lip_coral",
            name: "Coral Cream Satin",
            categoryId: "lipsticks",
            categoryName: "Lipstick Wells",
            shape: ItemMoldShape.rectBullet,
            size: const Size(40, 110),
            primaryColor: const Color(0xFFFF758F),
            secondaryColor: const Color(0xFFFFD166),
            iconEmoji: "💄",
            funDetail: "Sweet Blossom Coral Pink",
            targetPos: const Offset(144, 50),
          ),
          CategoryItem(
            id: "lip_nude",
            name: "Bare Peach Nude",
            categoryId: "lipsticks",
            categoryName: "Lipstick Wells",
            shape: ItemMoldShape.rectBullet,
            size: const Size(40, 110),
            primaryColor: const Color(0xFFFFB3C1),
            secondaryColor: const Color(0xFFFFD166),
            iconEmoji: "💄",
            funDetail: "Subtle Warm Nude Sheen",
            targetPos: const Offset(198, 50),
          ),

          // Compacts (3 items)
          CategoryItem(
            id: "powder_rose",
            name: "Rose Mineral Blush",
            categoryId: "powders",
            categoryName: "Compact Pans",
            shape: ItemMoldShape.circlePan,
            size: const Size(70, 70),
            primaryColor: const Color(0xFFFF4D6D),
            secondaryColor: const Color(0xFFFFF0F5),
            iconEmoji: "🌸",
            funDetail: "Pressed Floral Rose Petal",
            targetPos: const Offset(296, 60),
          ),
          CategoryItem(
            id: "powder_bronze",
            name: "Golden Bronzing Dome",
            categoryId: "powders",
            categoryName: "Compact Pans",
            shape: ItemMoldShape.circlePan,
            size: const Size(70, 70),
            primaryColor: const Color(0xFFDDA15E),
            secondaryColor: const Color(0xFFFEFAE0),
            iconEmoji: "☀️",
            funDetail: "Sun-kissed Golden Radiance",
            targetPos: const Offset(376, 60),
          ),
          CategoryItem(
            id: "powder_pearl",
            name: "Moonlit Highlighter",
            categoryId: "powders",
            categoryName: "Compact Pans",
            shape: ItemMoldShape.circlePan,
            size: const Size(70, 70),
            primaryColor: const Color(0xFFE0AAFF),
            secondaryColor: const Color(0xFFF3E8FF),
            iconEmoji: "✨",
            funDetail: "Iridescent Pearl Compact",
            targetPos: const Offset(456, 60),
          ),

          // Brushes (3 items)
          CategoryItem(
            id: "brush_powder",
            name: "Plush Powder Fluff",
            categoryId: "brushes",
            categoryName: "Brush Troughs",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(54, 130),
            primaryColor: const Color(0xFFFF85A1),
            secondaryColor: const Color(0xFFCCD9E8),
            iconEmoji: "🖌️",
            funDetail: "Ultra-soft Volumizing Bristles",
            targetPos: const Offset(38, 245),
          ),
          CategoryItem(
            id: "brush_contour",
            name: "Angled Contour Sculpt",
            categoryId: "brushes",
            categoryName: "Brush Troughs",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(50, 130),
            primaryColor: const Color(0xFFB5179E),
            secondaryColor: const Color(0xFFCCD9E8),
            iconEmoji: "🖌️",
            funDetail: "Precision Chiseled Angled Cut",
            targetPos: const Offset(112, 245),
          ),
          CategoryItem(
            id: "brush_fan",
            name: "Glow Fan Brush",
            categoryId: "brushes",
            categoryName: "Brush Troughs",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(50, 130),
            primaryColor: const Color(0xFF48CAE4),
            secondaryColor: const Color(0xFFCCD9E8),
            iconEmoji: "🪶",
            funDetail: "Featherlight Sweeping Fan",
            targetPos: const Offset(184, 245),
          ),

          // Fragrance (2 items)
          CategoryItem(
            id: "perfume_crystal",
            name: "Crystal Rose Parfum",
            categoryId: "fragrance",
            categoryName: "Crystal Pedestals",
            shape: ItemMoldShape.pedestalBottle,
            size: const Size(80, 120),
            primaryColor: const Color(0xFFFF70A6),
            secondaryColor: const Color(0xFFFFD166),
            iconEmoji: "🧴",
            funDetail: "Heavy Faceted Glass Flacon",
            targetPos: const Offset(315, 250),
          ),
          CategoryItem(
            id: "serum_orchid",
            name: "Orchid Night Serum",
            categoryId: "fragrance",
            categoryName: "Crystal Pedestals",
            shape: ItemMoldShape.pedestalBottle,
            size: const Size(70, 120),
            primaryColor: const Color(0xFF7209B7),
            secondaryColor: const Color(0xFFE2EAFc),
            iconEmoji: "🧪",
            funDetail: "Amber Glass Dropper Pipette",
            targetPos: const Offset(435, 250),
          ),
        ],
      ),

      // 2. Sweet Kawaii Candy Bento Box
      CategoryScenario(
        id: "candy_bento",
        title: "Kawaii Candy Bento",
        subtitle: "Sort Macarons, Sugar Stars, Gems & Biscuit Sticks into sweet molded cups",
        icon: "🍬",
        themeColor: const Color(0xFFFF9770),
        boardSize: const Size(560, 420),
        compartments: const [
          CategoryCompartment(
            id: "macarons",
            title: "French Macarons",
            emoji: "🍪",
            bounds: Rect.fromLTWH(20, 20, 250, 175),
            accentColor: Color(0xFF06D6A0),
            hint: "4 Circular Biscuit Cups",
          ),
          CategoryCompartment(
            id: "stars",
            title: "Sugar Star Jellies",
            emoji: "🌟",
            bounds: Rect.fromLTWH(290, 20, 250, 175),
            accentColor: Color(0xFFFFD166),
            hint: "3 Recessed 5-Point Star Molds",
          ),
          CategoryCompartment(
            id: "gems",
            title: "Honeycomb Gems",
            emoji: "💎",
            bounds: Rect.fromLTWH(20, 215, 250, 185),
            accentColor: Color(0xFF118AB2),
            hint: "3 Hexagonal Crystal Cells",
          ),
          CategoryCompartment(
            id: "sticks",
            title: "Pocky Candy Sticks",
            emoji: "🍡",
            bounds: Rect.fromLTWH(290, 215, 250, 185),
            accentColor: Color(0xFFFF70A6),
            hint: "2 Elongated Sweet Channels",
          ),
        ],
        items: [
          // Macarons
          CategoryItem(
            id: "mac_matcha",
            name: "Matcha Cream Macaron",
            categoryId: "macarons",
            categoryName: "French Macarons",
            shape: ItemMoldShape.circlePan,
            size: const Size(48, 48),
            primaryColor: const Color(0xFF52B788),
            secondaryColor: const Color(0xFFD8F3DC),
            iconEmoji: "🍵",
            funDetail: "Uji Green Tea Ganache",
            targetPos: const Offset(36, 50),
          ),
          CategoryItem(
            id: "mac_berry",
            name: "Raspberry Pink Macaron",
            categoryId: "macarons",
            categoryName: "French Macarons",
            shape: ItemMoldShape.circlePan,
            size: const Size(48, 48),
            primaryColor: const Color(0xFFFF4D6D),
            secondaryColor: const Color(0xFFFFCCD5),
            iconEmoji: "🍓",
            funDetail: "Tart Wild Raspberry Jam",
            targetPos: const Offset(94, 50),
          ),
          CategoryItem(
            id: "mac_lemon",
            name: "Lemon Curd Macaron",
            categoryId: "macarons",
            categoryName: "French Macarons",
            shape: ItemMoldShape.circlePan,
            size: const Size(48, 48),
            primaryColor: const Color(0xFFFFD166),
            secondaryColor: const Color(0xFFFFF3B0),
            iconEmoji: "🍋",
            funDetail: "Zesty Sicilian Lemon",
            targetPos: const Offset(152, 50),
          ),
          CategoryItem(
            id: "mac_lavender",
            name: "Lavender Honey Macaron",
            categoryId: "macarons",
            categoryName: "French Macarons",
            shape: ItemMoldShape.circlePan,
            size: const Size(48, 48),
            primaryColor: const Color(0xFFB5838D),
            secondaryColor: const Color(0xFFE5D4ED),
            iconEmoji: "🪻",
            funDetail: "Floral Blossom Honey",
            targetPos: const Offset(210, 50),
          ),

          // Sugar Stars
          CategoryItem(
            id: "star_citron",
            name: "Sparkle Citron Star",
            categoryId: "stars",
            categoryName: "Sugar Star Jellies",
            shape: ItemMoldShape.star,
            size: const Size(60, 60),
            primaryColor: const Color(0xFFFFB703),
            secondaryColor: const Color(0xFFFFF3B0),
            iconEmoji: "⭐",
            funDetail: "Crystalline Sparkling Sugar",
            targetPos: const Offset(310, 60),
          ),
          CategoryItem(
            id: "star_berry",
            name: "Sugar Strawberry Star",
            categoryId: "stars",
            categoryName: "Sugar Star Jellies",
            shape: ItemMoldShape.star,
            size: const Size(60, 60),
            primaryColor: const Color(0xFFFF006E),
            secondaryColor: const Color(0xFFFFC2D4),
            iconEmoji: "💖",
            funDetail: "Sweet Glazed Jelly Star",
            targetPos: const Offset(385, 60),
          ),
          CategoryItem(
            id: "star_mint",
            name: "Frosted Peppermint Star",
            categoryId: "stars",
            categoryName: "Sugar Star Jellies",
            shape: ItemMoldShape.star,
            size: const Size(60, 60),
            primaryColor: const Color(0xFF06D6A0),
            secondaryColor: const Color(0xFFC7F9CC),
            iconEmoji: "❄️",
            funDetail: "Crisp Peppermint Shimmer",
            targetPos: const Offset(460, 60),
          ),

          // Hexagon Gems
          CategoryItem(
            id: "gem_sapphire",
            name: "Sapphire Gum Drop",
            categoryId: "gems",
            categoryName: "Honeycomb Gems",
            shape: ItemMoldShape.hexagon,
            size: const Size(64, 64),
            primaryColor: const Color(0xFF0077B6),
            secondaryColor: const Color(0xFF90E0EF),
            iconEmoji: "💎",
            funDetail: "Faceted Blue Raspberry",
            targetPos: const Offset(35, 255),
          ),
          CategoryItem(
            id: "gem_emerald",
            name: "Emerald Lime Crystal",
            categoryId: "gems",
            categoryName: "Honeycomb Gems",
            shape: ItemMoldShape.hexagon,
            size: const Size(64, 64),
            primaryColor: const Color(0xFF2D6A4F),
            secondaryColor: const Color(0xFF74C69D),
            iconEmoji: "🟢",
            funDetail: "Crisp Key Lime Gummy",
            targetPos: const Offset(110, 255),
          ),
          CategoryItem(
            id: "gem_ruby",
            name: "Ruby Cherry Crystal",
            categoryId: "gems",
            categoryName: "Honeycomb Gems",
            shape: ItemMoldShape.hexagon,
            size: const Size(64, 64),
            primaryColor: const Color(0xFFD90429),
            secondaryColor: const Color(0xFFFF758F),
            iconEmoji: "🔴",
            funDetail: "Dark Cherry Facet",
            targetPos: const Offset(185, 255),
          ),

          // Sticks
          CategoryItem(
            id: "stick_strawberry",
            name: "Strawberry Cream Pocky",
            categoryId: "sticks",
            categoryName: "Pocky Candy Sticks",
            shape: ItemMoldShape.longBar,
            size: const Size(200, 28),
            primaryColor: const Color(0xFFFF758F),
            secondaryColor: const Color(0xFFD4A373),
            iconEmoji: "🥢",
            funDetail: "Crispy Biscuit Dipped in Pink",
            targetPos: const Offset(315, 255),
          ),
          CategoryItem(
            id: "stick_matcha",
            name: "Matcha Velvet Pocky",
            categoryId: "sticks",
            categoryName: "Pocky Candy Sticks",
            shape: ItemMoldShape.longBar,
            size: const Size(200, 28),
            primaryColor: const Color(0xFF40916C),
            secondaryColor: const Color(0xFFD4A373),
            iconEmoji: "🥢",
            funDetail: "Earthy Roasted Green Tea Dip",
            targetPos: const Offset(315, 315),
          ),
        ],
      ),

      // 3. Pastel Stationery Drawer
      CategoryScenario(
        id: "stationery_drawer",
        title: "Pastel Desk Drawer",
        subtitle: "Classify Pens, Geometry Sets, Paper Clips & Erasers into molded trays",
        icon: "📐",
        themeColor: const Color(0xFF70D6FF),
        boardSize: const Size(560, 420),
        compartments: const [
          CategoryCompartment(
            id: "pens",
            title: "Pen Grooves",
            emoji: "✏️",
            bounds: Rect.fromLTWH(20, 20, 240, 175),
            accentColor: Color(0xFF3A86FF),
            hint: "4 Grooved Channels (Ascending)",
          ),
          CategoryCompartment(
            id: "drafting",
            title: "Geometric Drafting",
            emoji: "📐",
            bounds: Rect.fromLTWH(280, 20, 260, 175),
            accentColor: Color(0xFFFF006E),
            hint: "Triangle, Ruler & Protractor Molds",
          ),
          CategoryCompartment(
            id: "clips",
            title: "Notion Clips & Pins",
            emoji: "📎",
            bounds: Rect.fromLTWH(20, 215, 240, 185),
            accentColor: Color(0xFFFFBE0B),
            hint: "Felt Binder & Pushpin Tray",
          ),
          CategoryCompartment(
            id: "erasers",
            title: "Eraser & Tape Wells",
            emoji: "🧼",
            bounds: Rect.fromLTWH(280, 215, 260, 185),
            accentColor: Color(0xFF8338EC),
            hint: "Block Eraser & Donut Washi Tape",
          ),
        ],
        items: [
          // Pens
          CategoryItem(
            id: "pen_mint",
            name: "Mint Fineliner (0.38mm)",
            categoryId: "pens",
            categoryName: "Pen Grooves",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(36, 120),
            primaryColor: const Color(0xFF2EC4B6),
            secondaryColor: const Color(0xFFCBF3F0),
            iconEmoji: "🖋️",
            funDetail: "Needlepoint Archival Ink",
            targetPos: const Offset(36, 45),
          ),
          CategoryItem(
            id: "pen_lilac",
            name: "Lilac Gel Roller",
            categoryId: "pens",
            categoryName: "Pen Grooves",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(36, 125),
            primaryColor: const Color(0xFF9D4EDD),
            secondaryColor: const Color(0xFFE0AAFF),
            iconEmoji: "🖊️",
            funDetail: "Smooth Pastel Milk Gel",
            targetPos: const Offset(90, 42),
          ),
          CategoryItem(
            id: "pen_peach",
            name: "Peach Chisel Highlighter",
            categoryId: "pens",
            categoryName: "Pen Grooves",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(36, 130),
            primaryColor: const Color(0xFFFF9E00),
            secondaryColor: const Color(0xFFFFE3A8),
            iconEmoji: "🖍️",
            funDetail: "Dual Bevel Fluorescent Tip",
            targetPos: const Offset(144, 40),
          ),
          CategoryItem(
            id: "pen_gold",
            name: "Rose Gold Fountain Pen",
            categoryId: "pens",
            categoryName: "Pen Grooves",
            shape: ItemMoldShape.slenderBrush,
            size: const Size(36, 135),
            primaryColor: const Color(0xFFB56576),
            secondaryColor: const Color(0xFFFFD166),
            iconEmoji: "✒️",
            funDetail: "14K Gold Flexible Nib",
            targetPos: const Offset(198, 38),
          ),

          // Drafting
          CategoryItem(
            id: "draft_triangle",
            name: "Drafting Set Triangle 45°",
            categoryId: "drafting",
            categoryName: "Geometric Drafting",
            shape: ItemMoldShape.triangle,
            size: const Size(80, 80),
            primaryColor: const Color(0xFFFF006E),
            secondaryColor: const Color(0xFFFFCCD5),
            iconEmoji: "📐",
            funDetail: "Clear Acrylic Triangle Mold",
            targetPos: const Offset(295, 55),
          ),
          CategoryItem(
            id: "draft_ruler",
            name: "Golden Precision Ruler",
            categoryId: "drafting",
            categoryName: "Geometric Drafting",
            shape: ItemMoldShape.longBar,
            size: const Size(130, 30),
            primaryColor: const Color(0xFFFFD166),
            secondaryColor: const Color(0xFFFFF3B0),
            iconEmoji: "📏",
            funDetail: "Laser-etched Metric Scales",
            targetPos: const Offset(390, 55),
          ),
          CategoryItem(
            id: "draft_protractor",
            name: "Pastel Protractor 180°",
            categoryId: "drafting",
            categoryName: "Geometric Drafting",
            shape: ItemMoldShape.circlePan,
            size: const Size(80, 50),
            primaryColor: const Color(0xFF3A86FF),
            secondaryColor: const Color(0xFFCBE3FB),
            iconEmoji: "🧭",
            funDetail: "Half-Circle Angle Gauge",
            targetPos: const Offset(415, 105),
          ),

          // Clips
          CategoryItem(
            id: "clip_binder",
            name: "Bow Pastel Binder Clip",
            categoryId: "clips",
            categoryName: "Notion Clips & Pins",
            shape: ItemMoldShape.rectBullet,
            size: const Size(50, 60),
            primaryColor: const Color(0xFFFF70A6),
            secondaryColor: const Color(0xFFE2E8F0),
            iconEmoji: "🎀",
            funDetail: "High-tension Steel Foldback",
            targetPos: const Offset(40, 260),
          ),
          CategoryItem(
            id: "clip_star",
            name: "Golden Star Pushpin",
            categoryId: "clips",
            categoryName: "Notion Clips & Pins",
            shape: ItemMoldShape.star,
            size: const Size(50, 50),
            primaryColor: const Color(0xFFFFD166),
            secondaryColor: const Color(0xFFFFE3A8),
            iconEmoji: "⭐",
            funDetail: "Corkboard Decorative Star Pin",
            targetPos: const Offset(110, 260),
          ),
          CategoryItem(
            id: "clip_paperclip",
            name: "Cloud Coated Paperclip",
            categoryId: "clips",
            categoryName: "Notion Clips & Pins",
            shape: ItemMoldShape.longBar,
            size: const Size(55, 30),
            primaryColor: const Color(0xFF48CAE4),
            secondaryColor: const Color(0xFFE2EAFc),
            iconEmoji: "☁️",
            funDetail: "Smooth Vinyl Sheathed Wire",
            targetPos: const Offset(180, 260),
          ),

          // Erasers & Tape
          CategoryItem(
            id: "eraser_block",
            name: "Pastel Block Gum Eraser",
            categoryId: "erasers",
            categoryName: "Eraser & Tape Wells",
            shape: ItemMoldShape.rectBullet,
            size: const Size(60, 45),
            primaryColor: const Color(0xFF8338EC),
            secondaryColor: const Color(0xFFE0AAFF),
            iconEmoji: "🧼",
            funDetail: "Dust-Free Non-Smear Rubber",
            targetPos: const Offset(310, 265),
          ),
          CategoryItem(
            id: "tape_washi",
            name: "Floral Washi Tape Roll",
            categoryId: "erasers",
            categoryName: "Eraser & Tape Wells",
            shape: ItemMoldShape.circlePan,
            size: const Size(70, 70),
            primaryColor: const Color(0xFFFF006E),
            secondaryColor: const Color(0xFFFFF0F5),
            iconEmoji: "🌸",
            funDetail: "Japanese Decorative Masking Tape",
            targetPos: const Offset(420, 255),
          ),
        ],
      ),
    ];
  }

  void _loadScenario(int index) {
    setState(() {
      _currentScenarioIdx = index;
      _activeScenario = _scenarios[index];
      // Clone items and scatter them in staging tray
      _currentItems = _activeScenario.items.map((it) => it.clone()).toList();
      _selectedItemId = _currentItems.first.id;
      _feedbackMessage = null;
      _isFeedbackError = false;
      _isCompleted = false;
      _zoomController.value = Matrix4.identity();
    });
  }

  void _selectItem(String id) {
    setState(() {
      _selectedItemId = id;
    });
    _haptics.tickNudge();
    _audio.playClick();
  }

  /// Handles attempting to drop or place an item into a compartment or position.
  void _attemptPlaceItem(CategoryItem item, Offset dropTarget) {
    // Find which compartment bounds contains the drop point (or nearest)
    CategoryCompartment? targetCompartment;
    for (final comp in _activeScenario.compartments) {
      if (comp.bounds.contains(dropTarget)) {
        targetCompartment = comp;
        break;
      }
    }

    if (targetCompartment == null) {
      // Dropped outside all compartments
      setState(() {
        _feedbackMessage = "Drag inside an organizer compartment! 📦";
        _isFeedbackError = true;
      });
      _haptics.tickNudge();
      return;
    }

    final comp = targetCompartment;

    // CATEGORY VALIDATION CHECK!
    if (comp.id != item.categoryId) {
      // OCD REJECTION!
      setState(() {
        _feedbackMessage = "❌ WRONG CATEGORY! '${item.name}' belongs in ${item.categoryName}!";
        _isFeedbackError = true;
      });
      _haptics.deviationWarning();
      return;
    }

    // Correct Category! Place in mold and calculate deviation
    final dist = (dropTarget - item.targetPos).distance;
    final maxTolerance = math.max(item.size.width, item.size.height) * 0.8;
    final devPercent = ((dist / maxTolerance) * 100.0).clamp(0.0, 100.0);

    setState(() {
      item.isPlaced = true;
      // If user dropped within 12px of target seat, snap into 0.000% lock!
      if (dist < 12.0) {
        item.currentPos = item.targetPos;
        item.deviationPercent = 0.000;
        _feedbackMessage = "PERFECT SNAP! 💖 0.000% Seated in ${comp.title}!";
        _isFeedbackError = false;
        _haptics.itemPerfectionSnap();
        _audio.playLock();
      } else {
        item.currentPos = dropTarget;
        item.deviationPercent = devPercent;
        _feedbackMessage = "Categorized! Nudge to achieve ≤ 0.100% seating.";
        _isFeedbackError = false;
        _haptics.gridSnapTick();
        _audio.playClick();
      }
    });

    _checkCompletion();
  }

  void _nudgeSelectedItem(Offset delta) {
    if (_selectedItemId == null) return;
    final item = _currentItems.firstWhere((it) => it.id == _selectedItemId);
    if (!item.isPlaced) {
      setState(() {
        _feedbackMessage = "Place item into its category compartment first!";
        _isFeedbackError = true;
      });
      return;
    }

    setState(() {
      item.currentPos += delta;
      final dist = (item.currentPos - item.targetPos).distance;
      final maxTolerance = math.max(item.size.width, item.size.height) * 0.8;
      item.deviationPercent = ((dist / maxTolerance) * 100.0).clamp(0.0, 100.0);

      if (item.deviationPercent <= 0.100) {
        item.currentPos = item.targetPos;
        item.deviationPercent = 0.000;
        _feedbackMessage = "GOLDEN LOCK! ✨ ${item.name} perfectly seated (0.000%)";
        _isFeedbackError = false;
        _haptics.itemPerfectionSnap();
        _audio.playLock();
      } else {
        _haptics.tickNudge();
      }
    });

    _checkCompletion();
  }

  void _checkCompletion() {
    final allPlaced = _currentItems.every((it) => it.isPlaced);
    final allAligned = _currentItems.every((it) => it.deviationPercent <= 0.100);

    if (allPlaced && allAligned && !_isCompleted) {
      setState(() {
        _isCompleted = true;
        _feedbackMessage = "🎉 ORGANIZER HARMONY! 100% Categorized & Aligned!";
      });
      _haptics.levelMasteredRhythm();
      _audio.playSuccess();
      _showCompletionDialog();
    }
  }

  void _showCompletionDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFF9F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            const Text("💖", style: TextStyle(fontSize: 28)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                "${_activeScenario.title} Flawless!",
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF2E2028)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Every single item is categorized into its designated molded compartment with strictly ≤ 0.100% deviation! True OCD bliss.",
              style: TextStyle(fontSize: 13, color: Color(0xFF5A444D), height: 1.4),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8FDF5),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF06D6A0)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.verified, color: Color(0xFF06D6A0), size: 24),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "CATEGORY PURITY: 100%\nSEATING PRECISION: 0.000%",
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF0F5132)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _loadScenario(_currentScenarioIdx);
            },
            child: const Text("REORGANIZE", style: TextStyle(color: Color(0xFF8A6B75), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              final nextIdx = (_currentScenarioIdx + 1) % _scenarios.length;
              _loadScenario(nextIdx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF70A6),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text("NEXT ORGANIZER", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    double step = 0.5;
    if (HardwareKeyboard.instance.isShiftPressed) {
      step = 2.0;
    } else if (HardwareKeyboard.instance.isAltPressed) {
      step = 0.1;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _nudgeSelectedItem(Offset(0, -step));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _nudgeSelectedItem(Offset(0, step));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _nudgeSelectedItem(Offset(-step, 0));
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _nudgeSelectedItem(Offset(step, 0));
    } else if (event.logicalKey == LogicalKeyboardKey.tab) {
      // Cycle selected item
      final curIdx = _currentItems.indexWhere((it) => it.id == _selectedItemId);
      final nextIdx = (curIdx + 1) % _currentItems.length;
      _selectItem(_currentItems[nextIdx].id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final placedCount = _currentItems.where((it) => it.isPlaced).length;
    final alignedCount = _currentItems.where((it) => it.deviationPercent <= 0.100).length;
    final selectedItem = _currentItems.firstWhere((it) => it.id == _selectedItemId, orElse: () => _currentItems.first);

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFFDF9),
        appBar: AppBar(
          backgroundColor: const Color(0xFFFFF9F5),
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: Color(0xFF4A343D)),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Row(
            children: [
              Text(_activeScenario.icon, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _activeScenario.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF2E2028),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      "Sort & Fit by Category • $placedCount/${_currentItems.length} Placed",
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF8A6B75)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            // Theme Switcher Button
            PopupMenuButton<int>(
              tooltip: "Switch Theme",
              icon: const Icon(Icons.style, color: Color(0xFFFF70A6)),
              onSelected: _loadScenario,
              itemBuilder: (ctx) => [
                for (int i = 0; i < _scenarios.length; i++)
                  PopupMenuItem(
                    value: i,
                    child: Row(
                      children: [
                        Text(_scenarios[i].icon, style: const TextStyle(fontSize: 18)),
                        const SizedBox(width: 8),
                        Text(_scenarios[i].title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                  ),
              ],
            ),
            IconButton(
              icon: Icon(_isSidePanelOpen ? Icons.view_sidebar : Icons.view_sidebar_outlined, color: const Color(0xFFFF70A6)),
              tooltip: "Toggle Staging Tray",
              onPressed: () {
                _haptics.tickNudge();
                setState(() => _isSidePanelOpen = !_isSidePanelOpen);
              },
            ),
            IconButton(
              icon: Icon(_showGhostMolds ? Icons.visibility : Icons.visibility_off, color: const Color(0xFF8A6B75)),
              tooltip: "Toggle Mold Outlines",
              onPressed: () {
                _haptics.tickNudge();
                setState(() => _showGhostMolds = !_showGhostMolds);
              },
            ),
            IconButton(
              icon: const Icon(Icons.zoom_out_map, size: 20, color: Color(0xFF8A6B75)),
              tooltip: "Reset View (100%)",
              onPressed: () {
                _haptics.tickNudge();
                _zoomController.value = Matrix4.identity();
              },
            ),
            IconButton(
              icon: const Icon(Icons.restart_alt, size: 20, color: Color(0xFF8A6B75)),
              tooltip: "Reset Organizer",
              onPressed: () {
                _haptics.tickNudge();
                _loadScenario(_currentScenarioIdx);
              },
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 800;

              // The Visual Organizer Board
              final organizerBoardWidget = InteractiveViewer(
                transformationController: _zoomController,
                minScale: 0.6,
                maxScale: 3.5,
                boundaryMargin: const EdgeInsets.all(40),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Container(
                      width: _activeScenario.boardSize.width,
                      height: _activeScenario.boardSize.height,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF3EC),
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                        border: Border.all(color: const Color(0xFFFFD8E1), width: 3),
                      ),
                      child: Stack(
                        children: [
                          // 1. Draw Compartment Recesses
                          for (final comp in _activeScenario.compartments)
                            Positioned.fromRect(
                              rect: comp.bounds,
                              child: _buildCompartmentWidget(comp),
                            ),

                          // 2. DragTarget layer to receive items
                          DragTarget<CategoryItem>(
                            onWillAcceptWithDetails: (details) => true,
                            onAcceptWithDetails: (details) {
                              // Local coordinates inside board
                              final renderBox = context.findRenderObject() as RenderBox?;
                              if (renderBox != null) {
                                // Calculate drop target relative to the board
                              }
                            },
                            builder: (context, candidateData, rejectedData) {
                              return const SizedBox.expand();
                            },
                          ),

                          // 3. Mold ghost outlines for precision alignment
                          if (_showGhostMolds)
                            for (final item in _currentItems)
                              Positioned(
                                left: item.targetPos.dx,
                                top: item.targetPos.dy,
                                child: _buildGhostMold(item),
                              ),

                          // 4. Placed items on the board
                          for (final item in _currentItems)
                            if (item.isPlaced)
                              Positioned(
                                left: item.currentPos.dx,
                                top: item.currentPos.dy,
                                child: GestureDetector(
                                  onTap: () => _selectItem(item.id),
                                  onPanUpdate: (details) {
                                    _selectItem(item.id);
                                    _attemptPlaceItem(item, item.currentPos + details.delta);
                                  },
                                  child: _buildItemWidget(item, isSelected: item.id == _selectedItemId),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

              // Staging Tray & Controls Panel
              final sidePanelWidget = _buildSidePanel(
                isDesktop: isDesktop,
                selectedItem: selectedItem,
                placedCount: placedCount,
                alignedCount: alignedCount,
              );

              if (isDesktop) {
                final sideWidth = math.min(380.0, constraints.maxWidth * 0.40);
                return Row(
                  children: [
                    Expanded(
                      child: Container(
                        color: Colors.white,
                        child: Stack(
                          children: [
                            organizerBoardWidget,
                            if (_feedbackMessage != null)
                              Positioned(
                                top: 16,
                                left: 24,
                                right: 24,
                                child: _buildFeedbackBanner(),
                              ),
                            if (!_isSidePanelOpen)
                              Positioned(
                                top: 12,
                                right: 12,
                                child: ElevatedButton.icon(
                                  onPressed: () => setState(() => _isSidePanelOpen = true),
                                  icon: const Icon(Icons.category, size: 14),
                                  label: const Text("TRAY & NUDGE", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFFF70A6),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_isSidePanelOpen)
                      SizedBox(
                        width: sideWidth,
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFF9F5),
                            border: Border(left: BorderSide(color: Color(0xFFFFCCD5), width: 1.5)),
                          ),
                          child: Scrollbar(
                            controller: _sideScrollController,
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              controller: _sideScrollController,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              child: sidePanelWidget,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              } else {
                // Mobile vertical flow
                return Column(
                  children: [
                    if (_feedbackMessage != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: _buildFeedbackBanner(),
                      ),
                    Expanded(child: organizerBoardWidget),
                    Container(
                      height: 280,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFF9F5),
                        border: Border(top: BorderSide(color: Color(0xFFFFCCD5), width: 1.5)),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: sidePanelWidget,
                      ),
                    ),
                  ],
                );
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _buildFeedbackBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: _isFeedbackError ? const Color(0xFFFFE5EC) : const Color(0xFFE8FDF5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isFeedbackError ? const Color(0xFFFF0055) : const Color(0xFF06D6A0),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: (_isFeedbackError ? const Color(0xFFFF0055) : const Color(0xFF06D6A0)).withValues(alpha: 0.15),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(
            _isFeedbackError ? Icons.error_outline : Icons.check_circle_outline,
            size: 16,
            color: _isFeedbackError ? const Color(0xFFFF0055) : const Color(0xFF06D6A0),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _feedbackMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _isFeedbackError ? const Color(0xFF900C3F) : const Color(0xFF0F5132),
              ),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.close, size: 14, color: Colors.black45),
            onPressed: () => setState(() => _feedbackMessage = null),
          ),
        ],
      ),
    );
  }

  Widget _buildCompartmentWidget(CategoryCompartment comp) {
    // Count items in this compartment
    final totalInComp = _currentItems.where((it) => it.categoryId == comp.id).length;
    final placedInComp = _currentItems.where((it) => it.categoryId == comp.id && it.isPlaced).length;
    final isFull = placedInComp == totalInComp;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isFull ? const Color(0xFF06D6A0) : comp.accentColor.withValues(alpha: 0.5),
          width: isFull ? 2.5 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: comp.accentColor.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Header Bar
          Positioned(
            top: 6,
            left: 8,
            right: 8,
            child: Row(
              children: [
                Text(comp.emoji, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    comp.title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                      color: comp.accentColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (isFull ? const Color(0xFF06D6A0) : comp.accentColor).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    "$placedInComp/$totalInComp",
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      color: isFull ? const Color(0xFF06D6A0) : comp.accentColor,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Dropping receiver highlight
          Positioned.fill(
            child: DragTarget<CategoryItem>(
              onWillAcceptWithDetails: (details) => true,
              onAcceptWithDetails: (details) {
                _selectItem(details.data.id);
                // Drop to the item's target position if dropped in right compartment
                _attemptPlaceItem(details.data, details.data.targetPos);
              },
              builder: (context, candidateData, rejectedData) {
                final isHovered = candidateData.isNotEmpty;
                if (!isHovered) return const SizedBox.shrink();
                return Container(
                  decoration: BoxDecoration(
                    color: comp.accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: comp.accentColor, width: 2),
                  ),
                  child: Center(
                    child: Text(
                      "DROP INTO ${comp.title.toUpperCase()} ✨",
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: comp.accentColor,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGhostMold(CategoryItem item) {
    return Container(
      width: item.size.width,
      height: item.size.height,
      decoration: BoxDecoration(
        color: const Color(0xFFE9ECEF).withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(item.shape == ItemMoldShape.circlePan ? 50 : 8),
        border: Border.all(
          color: const Color(0xFFCED4DA),
          width: 1.2,
          style: BorderStyle.solid,
        ),
      ),
      child: Center(
        child: Opacity(
          opacity: 0.35,
          child: Text(item.iconEmoji, style: const TextStyle(fontSize: 14)),
        ),
      ),
    );
  }

  Widget _buildItemWidget(CategoryItem item, {required bool isSelected}) {
    final isLocked = item.deviationPercent <= 0.100;

    return Container(
      width: item.size.width,
      height: item.size.height,
      decoration: BoxDecoration(
        color: item.primaryColor,
        borderRadius: BorderRadius.circular(item.shape == ItemMoldShape.circlePan ? 50 : 8),
        border: Border.all(
          color: isLocked
              ? const Color(0xFF06D6A0)
              : isSelected
                  ? const Color(0xFFFFD166)
                  : Colors.white,
          width: isLocked ? 2.5 : (isSelected ? 2.0 : 1.2),
        ),
        boxShadow: [
          BoxShadow(
            color: (isLocked ? const Color(0xFF06D6A0) : item.primaryColor).withValues(alpha: 0.35),
            blurRadius: isLocked ? 10 : 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          Center(
            child: Text(
              item.iconEmoji,
              style: TextStyle(fontSize: math.min(item.size.width, item.size.height) * 0.45),
            ),
          ),
          if (isLocked)
            Positioned(
              top: 2,
              right: 2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  color: Color(0xFF06D6A0),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, size: 8, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSidePanel({
    required bool isDesktop,
    required CategoryItem selectedItem,
    required int placedCount,
    required int alignedCount,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Category Checklist & Statistics
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFCCD5), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text("📋", style: TextStyle(fontSize: 16)),
                  const SizedBox(width: 6),
                  const Flexible(
                    child: Text(
                      "ORGANIZER PROGRESS",
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF2E2028)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    "$placedCount/${_currentItems.length} Placed",
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFFF0055)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: _currentItems.isEmpty ? 0 : placedCount / _currentItems.length,
                backgroundColor: const Color(0xFFF3EAEF),
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF06D6A0)),
                minHeight: 6,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      "≤ 0.100% Precision: $alignedCount/${_currentItems.length}",
                      style: const TextStyle(fontSize: 10, color: Color(0xFF8A6B75), fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    alignedCount == _currentItems.length ? "PERFECT 💖" : "SEATING NEEDED",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: alignedCount == _currentItems.length ? const Color(0xFF06D6A0) : const Color(0xFFFF9770),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Unsorted / Staging Tray
        const Text(
          "📦 UNORGANIZED STAGING TRAY (DRAG OR TAP TO PLACE)",
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.5, color: Color(0xFF8A6B75)),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF6F0),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFD8E1), width: 1.5),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in _currentItems)
                Draggable<CategoryItem>(
                  data: item,
                  feedback: Material(
                    color: Colors.transparent,
                    child: _buildItemWidget(item, isSelected: true),
                  ),
                  childWhenDragging: Opacity(
                    opacity: 0.4,
                    child: _buildStagingChip(item, isSelected: item.id == _selectedItemId),
                  ),
                  child: InkWell(
                    onTap: () {
                      _selectItem(item.id);
                      if (!item.isPlaced) {
                        // Quick place into target compartment
                        _attemptPlaceItem(item, item.targetPos);
                      }
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: _buildStagingChip(item, isSelected: item.id == _selectedItemId),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Fine Nudge D-Pad Console
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFCCD5), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text("🎯", style: TextStyle(fontSize: 14)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selectedItem.name,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF2E2028)),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          selectedItem.isPlaced
                              ? "Deviation: ${selectedItem.deviationPercent.toStringAsFixed(3)}% ${selectedItem.deviationPercent <= 0.100 ? '✓' : ''}"
                              : "Status: In Unsorted Tray",
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                            color: selectedItem.deviationPercent <= 0.100 ? const Color(0xFF06D6A0) : const Color(0xFFFF0055),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selectedItem.isPlaced)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        backgroundColor: const Color(0xFFFFF0F5),
                      ),
                      onPressed: () {
                        setState(() {
                          selectedItem.isPlaced = false;
                          selectedItem.deviationPercent = 100.0;
                          _feedbackMessage = "Returned '${selectedItem.name}' to staging tray.";
                          _isFeedbackError = false;
                        });
                        _haptics.tickNudge();
                      },
                      icon: const Icon(Icons.undo, size: 12, color: Color(0xFFFF0055)),
                      label: const Text("UNSEAT", style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFFF0055))),
                    ),
                ],
              ),
              const SizedBox(height: 10),

              // Micro Nudge D-Pad Buttons
              Center(
                child: Column(
                  children: [
                    _buildNudgeBtn(Icons.arrow_upward, const Offset(0, -0.5)),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildNudgeBtn(Icons.arrow_back, const Offset(-0.5, 0)),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            if (selectedItem.isPlaced) {
                              _attemptPlaceItem(selectedItem, selectedItem.targetPos);
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF06D6A0),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text("SNAP 0.0%", style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900)),
                        ),
                        const SizedBox(width: 8),
                        _buildNudgeBtn(Icons.arrow_forward, const Offset(0.5, 0)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _buildNudgeBtn(Icons.arrow_downward, const Offset(0, 0.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStagingChip(CategoryItem item, {required bool isSelected}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: item.isPlaced ? const Color(0xFFE8FDF5) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: item.isPlaced
              ? const Color(0xFF06D6A0)
              : isSelected
                  ? const Color(0xFFFF70A6)
                  : const Color(0xFFFFCCD5),
          width: isSelected ? 2.0 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 4,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(item.iconEmoji, style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 4),
          Text(
            item.name,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: item.isPlaced ? const Color(0xFF0F5132) : const Color(0xFF2E2028),
            ),
          ),
          if (item.isPlaced) ...[
            const SizedBox(width: 4),
            const Icon(Icons.check_circle, size: 12, color: Color(0xFF06D6A0)),
          ],
        ],
      ),
    );
  }

  Widget _buildNudgeBtn(IconData icon, Offset delta) {
    return InkWell(
      onTap: () => _nudgeSelectedItem(delta),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: const Color(0xFFF3EAEF),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFFCCD5)),
        ),
        child: Icon(icon, size: 16, color: const Color(0xFF4A343D)),
      ),
    );
  }
}
