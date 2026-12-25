# 《留白拼貼師》Voidpatch — Godot 4.8 原創專案

一款以**像素不規則拼貼**為視覺招牌、以**「刻意圍出封閉留白空洞」**為核心的反直覺空間博弈構築遊戲。

> **線上直接試玩（免下載、瀏覽器開啟即玩）**：https://zhazha1129.github.io/Voidpatch/

## 一、如何啟動遊戲

1. 開啟 **Godot 4.8**（本機路徑：`D:\Godot_v4.8-stable_win64.exe`）。
2. 點選「匯入（Import）」，選擇 `D:\留白拼貼師\project.godot`。
3. 開啟專案後按 **`F5`** 即可直接遊玩！

## 二、專案資料夾分類結構

```text
D:\留白拼貼師\
├── project.godot                # Godot 4.8 專案設定檔
├── icon.png                     # 像素不規則留白風格遊戲圖示
├── README.md                    # 本說明文件
│
├── assets/                      # 【美術與音效素材】
│   ├── textures/
│   │   ├── patterns/            #   6 種 16x16 不規則像素花紋貼圖（朱紅斜紋、靛藍點陣、赭黃格紋、苔綠波紋、梅紫噪點、金箔星屑）
│   │   ├── effects/             #   米紙底紋、裂痕、金繼金脈、留白光暈
│   │   └── ui/                  #   黃銅畫框雕花邊角、朱紅落款印章
│   ├── icons/                   #   4 種工具圖示 + 2 種狀態圖示 + 12 枚規則徽章像素圖示
│   └── audio/
│       ├── sfx/                 #   12 種復古手感音效（放置、旋轉、剪刀、空洞共鳴、裂痕、金繼、碎裂、跳分、蓋章、購買、勝敗）
│       └── bgm/                 #   畫室氛圍循環配樂（atelier_loop.wav）
│
├── data/                        # 【JSON 數值資料表 — 不寫程式也能調平衡】
│   ├── exhibitions.json         #   7 個展覽日目標分數、畫作次數與酬金
│   ├── textures.json            #   花紋名稱、配色、基礎格分與稀有度
│   ├── shapes.json              #   13 種不規則像素碎塊造型（座標陣列）
│   └── badges.json              #   12 種規則徽章價格、說明與圖示路徑
│
├── scenes/                      # 【Godot 場景檔】
│   ├── Main.tscn                #   主場景入口
│   └── ui/                      #   後續擴充獨立 UI 子場景預留目錄
│
├── scripts/                     # 【GDScript 腳本（依職責分類）】
│   ├── autoload/                #   GameData.gd（資料與存檔）、AudioManager.gd（音效池與配樂）
│   ├── core/                    #   BoardModel.gd、VoidAnalyzer.gd（Flood-Fill 空洞偵測）、ScoreEngine.gd
│   ├── game/                    #   BoardView.gd、PieceCardView.gd、MainController.gd
│   └── tests/                   #   verify_logic.gd（自動化規則驗證）
│
├── resources/                   # 【Godot 主題資源】
│   └── theme/voidpatch_theme.tres
│
└── docs/                        # 【企劃與擴充路線文件】
    └── GDD_留白拼貼師.md
```

## 三、操作方式

| 按鍵／操作 | 功能 |
| :--- | :--- |
| **滑鼠左鍵（20×20 畫框內）** | 放置當前隨機碎塊（1～5 格隨機形狀，右側僅預告下一個方塊） |
| **滑鼠右鍵** 或 **`R`** | 順時針旋轉 90° |
| **`F`** | 水平翻轉碎塊 |
| **`C`** | 啟動／取消「像素剪刀」（啟動後點擊右側「當前碎塊」亮格即可剪除 1 顆突出像素） |
| **`Space`** | 落款封框結算（至少放置 2 片後可用） |
| **`F11`** | 切換全螢幕 / 視窗模式 |
| **`ESC`** | 開啟／關閉暫停選單 |

## 四、不寫程式也能調整遊戲內容

你可以直接用記事本打開 `data/` 底下的 4 個 JSON 檔修改：
* 覺得難度太高或太低 → 修改 `data/exhibitions.json` 的 `target_score` 或 `reward_gold`。
* 想新增奇怪形狀的碎塊 → 在 `data/shapes.json` 新增一組 `[x, y]` 像素格座標。
* 想調整商店徽章價格 → 修改 `data/badges.json` 的 `cost`。
