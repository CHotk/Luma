import 'package:flutter/material.dart';

/// 全專案唯一可以寫死色碼的地方。
///
/// 規範：畫面裡不准出現 Color(0x...)，一律從這裡取。
/// 之後要調深淺或換色系，只改這個檔。
abstract final class AppColors {
  // 底色
  static const bg = Color(0xFF0C0C13);
  static const bgDeep = Color(0xFF0A0A10);

  // 文字。ink 最亮，ink3 最暗，照層級使用。
  static const ink = Color(0xFFF3F2F8);
  static const ink2 = Color(0xFFA3A2B2);
  static const ink3 = Color(0xFF74738A);

  // 主色
  static const accent = Color(0xFF7EA6FF);
  static const accentSolid = Color(0xFF2E6BFF);

  /// 主色的毛玻璃按鈕。上濃下淡，透得出背景但藍色還是看得出來，
  /// 太淡會跟一般面板分不出哪顆是主要動作。
  static const accentGlassTop = Color(0x9E2E6BFF);
  static const accentGlassBottom = Color(0x662E6BFF);
  static const accentGlassEdge = Color(0x737EA6FF);

  /// 語意色。跟主色分開，不可互相借用。
  /// 綠代表答對、黃代表接近、紅代表答錯，標誌和裝飾都不准用這三個。
  static const ok = Color(0xFF5FE08D);
  static const mid = Color(0xFFF5C763);
  static const bad = Color(0xFFFF938B);

  /// 單字四種狀態的標籤色。
  ///
  /// 待複習用棕色不用紅色：紅色是「答錯了」那一刻的顏色，
  /// 待複習是一個狀態不是一個錯誤，用暖棕比較不焦慮。
  /// 沒考過用灰色：它不是問題，只是還沒碰過，不該跟待複習搶注意力。
  static const statusMastered = ok;

  static const statusPending = Color(0xFFC9865A);
  static const statusUntested = Color(0xFF7C7B90);

  // 毛玻璃面板
  static const glassFill = Color(0x13FFFFFF);
  static const glassEdge = Color(0x24FFFFFF);
  static const glassHi = Color(0x21FFFFFF);

  /// 啟動畫面與背景的環境光。四團模糊色塊，暗底才看得出玻璃的邊。
  static const ambBlue = Color(0xFF2450D8);
  static const ambEmber = Color(0xFFC2521C);
  static const ambViolet = Color(0xFF6C2FCE);
  static const ambTeal = Color(0xFF0E7C6C);

  /// 標誌配色 10：直的一筆從白漸層到紫，橫的一筆淺藍半透明。
  static const markTop = Color(0xFFFFFFFF);
  static const markBottom = Color(0xFF9B7BFF);
  static const markArm = Color(0x8C7EA6FF);

  /// 日文軌道「櫻」配色（設計稿定案，見 `design-history/`）。日文首頁、
  /// 五十音手寫練習頁、練習紀錄頁都算同一個軌道，要用同一組主色跟
  /// 環境光，不能各畫各的——之前手寫練習頁沒接這組色，從粉色系的
  /// 日文首頁點進去畫面突然跳回英文軌道那組藍色系，很突兀
  /// （2026-09-18 使用者回饋：手寫練習那邊也要保持櫻色）。
  static const jpAccent = Color(0xFFEA92AC);

  /// 疊在 [jpAccent] 實色／高透明度底上的文字用這個，不用 [ink]——
  /// 淺粉底配全白字對比不夠。
  static const jpAccentInk = Color(0xFF241019);

  static const jpBg = Color(0xFF1B1420);
  static const jpAmb1 = Color(0xFF4A2036);
  static const jpAmb2 = Color(0xFF6B3550);
  static const jpAmb3 = Color(0xFF2E2440);
  static const jpAmb4 = Color(0xFF7A3F55);

  /// 日記功能主色（設計稿 04 定案，見 `design-history/`）。日記不是
  /// 語言學習的一部分，用鼠尾草綠跟英文軌道的藍、日文軌道的櫻分開，
  /// 低摩擦打卡的調性。
  static const diaryAccent = Color(0xFF8FBF9F);
  static const diaryAccentInk = Color(0xFF10241A);

  /// YT 頻道追蹤主色（設計稿 08 定案，見 `design-history/Yt頻道訂閱管理/`）
  /// ——貼近 YouTube 品牌紅，但只用在強調的地方（選中狀態、按鈕），
  /// 不是整片塗紅，跟 YouTube 自己深色模式的用色節制程度一致。
  static const ytAccent = Color(0xFFFF2D40);
  static const ytAccentInk = Color(0xFF2B0708);

  /// 頻道「置頂」標記專用色，跟 [ytAccent] 分開——置頂原本直接借用
  /// ytAccent（YouTube 品牌紅），畫出來就是一個紅色圖釘/紅色色條，
  /// 使用者回饋看起來刺眼像警示、很醜，而且跟品牌紅（選中狀態、按鈕）
  /// 語意混在一起分不出「這是置頂」還是「這是選中」（2026-09-30）。
  /// 用金銅色專門代表置頂，不管之後在哪裡畫置頂標記都用這個，
  /// 不要又混用別的色。
  static const ytPinAccent = Color(0xFFE0B15C);

  /// 頻道「冷藏」區（不常看但還不刪的，見 `YtChannel.coldAt`）專用色，
  /// 冰藍色，跟置頂的金色一冷一暖對比（2026-10-02 加）。
  static const ytColdAccent = Color(0xFF8EC5E8);

  /// 書櫃（2026-12-08，設計稿 `design-history/書櫃功能設計/`）。主色是
  /// 書頁的暖金色，跟其他功能的藍／櫻／綠分開。
  static const bookAccent = Color(0xFFE8B96A);
  static const bookAccentInk = Color(0xFF2A1C0C);

  /// 接案雷達（2026-12-10）：雷達掃描的天藍色。
  static const radarAccent = Color(0xFF5CC8FF);
  static const radarAccentInk = Color(0xFF06202E);
  static const radarSheet = Color(0xFF121A22);

  /// 木頭書櫃那一頁：櫃子內側的深色、層板上中下三段木色、讀完那天的紅緞帶、
  /// 讀到哪的金書籤。
  static const bookShelfInsideTop = Color(0xFF20150E);
  static const bookShelfInsideBottom = Color(0xFF2E1F15);
  static const bookPlankTop = Color(0xFF9A6A42);
  static const bookPlankMid = Color(0xFF6E4628);
  static const bookPlankBottom = Color(0xFF4A2E19);
  static const bookRibbon = Color(0xFFB43A2E);
  static const bookRibbonInk = Color(0xFFFBE9D6);

  /// 借閱卡：米色卡紙、藍色橫線、紅色歸還章、藍色借出章。
  static const bookCardPaper = Color(0xFFF3E6C9);
  static const bookCardInk = Color(0xFF3A2A1C);
  static const bookCardLine = Color(0x4D466EAA);
  static const bookStampRed = Color(0xFF9E2B20);
  static const bookStampBlue = Color(0xFF2E5CA0);

  /// 年度回顧的大卡漸層。
  static const bookHeroA = Color(0xFFC2552D);
  static const bookHeroB = Color(0xFFE39A3B);

  /// 封面底下的陰影、左邊書背的深淺、詳情／新增面板底色。
  static const bookShadow = Color(0x66000000);
  static const bookSpineDark = Color(0x47000000);
  static const bookSpineLight = Color(0x1FFFFFFF);
  static const bookSpineClear = Color(0x00000000);
  static const bookSheet = Color(0xFF1C1814);

  /// 時間軸上「今天」那條線。
  static const bookToday = Color(0xFFFF6B6B);

  /// 沒有封面圖時的書名色塊，依書名挑一個，同一本書每次都一樣。
  static const bookPalette = [
    Color(0xFF6B5B95),
    Color(0xFF2F6E5A),
    Color(0xFF955251),
    Color(0xFF2F5D7C),
    Color(0xFFB0773A),
    Color(0xFF7D4E6B),
    Color(0xFF3E7C3A),
    Color(0xFF8C5A3C),
    Color(0xFF1B3557),
    Color(0xFFB23A2E),
  ];
}
