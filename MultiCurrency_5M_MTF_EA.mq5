//+------------------------------------------------------------------+
//|                                      MultiCurrency_5M_MTF_EA.mq5 |
//|                                    5分足マルチ通貨MTFトレードEA   |
//|                                                                  |
//|  ロジック概要:                                                   |
//|  - VIXトレンドフィルター（US500ベース）                          |
//|  - 通貨強弱Index（8通貨の相対強度）                              |
//|  - MTF構造分析（1H/4H/Daily）                                    |
//|  - プライスアクション（BOS/CHoCH、オーダーブロック、トレンドライン）|
//|  - 構造ベースSL + トレーリングストップ                           |
//|  - コントラリアンモード（シグナル逆転）                          |
//|  - ドローダウンベースリスク調整                                  |
//|  - ATRボラティリティフィルター                                   |
//|  - 夏季フィルター                                                |
//|  - 保有時間制限                                                  |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.03"
#property strict

//--- インクルードファイル
#include <MultiCurrency_5M_MTF/VIXCalculator.mqh>
#include <MultiCurrency_5M_MTF/CurrencyStrength.mqh>
#include <MultiCurrency_5M_MTF/StructureAnalysis.mqh>
#include <MultiCurrency_5M_MTF/OrderBlockDetector.mqh>
#include <MultiCurrency_5M_MTF/TrendLineManager.mqh>
#include <MultiCurrency_5M_MTF/MultiTimeframe.mqh>
#include <MultiCurrency_5M_MTF/TradeExecutor.mqh>
#include <MultiCurrency_5M_MTF/Dashboard.mqh>
#include <MultiCurrency_5M_MTF/RiskManager.mqh>
#include <MultiCurrency_5M_MTF/ONNXPredictor.mqh>
#include <Trade/Trade.mqh>

//+------------------------------------------------------------------+
//| ロット計算モード                                                  |
//+------------------------------------------------------------------+
enum ENUM_LOT_MODE
{
   LOT_MODE_FIXED = 0,      // 固定ロット
   LOT_MODE_RISK_PERCENT    // リスク%ロット
};

//+------------------------------------------------------------------+
//| Input Parameters                                                  |
//+------------------------------------------------------------------+
//--- 基本設定
input group "=== 基本設定 ==="
input int      InpMagicNumber     = 123456;     // マジックナンバー
input bool     InpEnableTrading   = true;       // トレード有効

//--- ロット設定
input group "=== ロット設定 ==="
input ENUM_LOT_MODE InpLotMode    = LOT_MODE_RISK_PERCENT;  // ロット計算モード
input double   InpFixedLotSize    = 0.01;       // 固定ロットサイズ
input double   InpRiskPercent     = 1.0;        // 基本リスク%（残高に対して）

//--- リスク管理設定
input group "=== リスク管理設定 ==="
input double   InpDD_Level1       = 5.0;        // DDレベル1（%）
input double   InpDD_Level2       = 10.0;       // DDレベル2（%）
input double   InpDD_Level3       = 15.0;       // DDレベル3（%）
input double   InpDD_RiskMult1    = 0.75;       // レベル1時リスク倍率
input double   InpDD_RiskMult2    = 0.50;       // レベル2時リスク倍率
input double   InpDD_RiskMult3    = 0.25;       // レベル3時リスク倍率
input int      InpMaxConsecLosses = 5;          // 最大連敗（リカバリーモード突入）

//--- ATRフィルター設定
input group "=== ATRフィルター設定 ==="
input bool     InpATR_FilterOn    = true;       // ATRフィルター有効
input int      InpATR_Period      = 14;         // ATR期間
input double   InpATR_LowThreshold = 0.0005;    // ATR低ボラ閾値（スキップ）

//--- 夏季フィルター設定
input group "=== 夏季フィルター設定 ==="
input bool     InpSummer_FilterOn = true;       // 夏季フィルター有効
input int      InpSummer_StartMonth = 6;        // 夏季開始月
input int      InpSummer_EndMonth   = 8;        // 夏季終了月
input double   InpSummer_RiskMult   = 0.5;      // 夏季リスク倍率

//--- 保有時間制限
input group "=== 保有時間制限 ==="
input bool     InpTimeLimit_On    = true;       // 保有時間制限有効
input int      InpMaxHoldingMinutes = 30;       // 最大保有時間（分）

//--- VIX設定
input group "=== VIX設定 ==="
input int      InpVIX_Period      = 20;         // VIX計算期間
input double   InpVIX_Threshold   = 25.0;       // VIXしきい値
input bool     InpVIX_FilterOn    = true;       // VIXフィルター有効

//--- 通貨強弱設定
input group "=== 通貨強弱設定 ==="
input int      InpStrength_Period   = 14;       // 強弱計算期間
input double   InpStrength_MinDiff  = 2.0;      // 最小強弱差
input bool     InpStrength_FilterOn = true;     // 通貨強弱フィルター有効

//--- 構造分析設定
input group "=== 構造分析設定 ==="
input int      InpSwing_Lookback  = 10;         // スイング検出期間
input int      InpOB_Lookback     = 50;         // オーダーブロック検出期間

//--- MTF設定
input group "=== MTF設定 ==="
input ENUM_TIMEFRAMES InpTF_Higher1 = PERIOD_H1;  // 上位足1
input ENUM_TIMEFRAMES InpTF_Higher2 = PERIOD_H4;  // 上位足2
input ENUM_TIMEFRAMES InpTF_Higher3 = PERIOD_D1;  // 上位足3
input bool     InpMTF_FilterOn    = true;       // MTFフィルター有効

//--- トレード設定
input group "=== トレード設定 ==="
input double   InpRiskRewardRatio = 2.0;        // リスクリワード比率（TP:SL）
input int      InpTrailingStart   = 20;         // トレーリング開始(pips)
input int      InpTrailingStep    = 5;          // トレーリングステップ(pips)
input int      InpMaxSpread       = 30;         // 最大スプレッド(points)

//--- ONNX予測設定
input group "=== ONNX予測設定 ==="
input bool     InpONNX_Enabled    = false;      // ONNX予測を使用
input string   InpONNX_ModelPath  = "models\\price_predictor.onnx";  // ONNXモデルパス
input double   InpONNX_Threshold  = 0.15;       // 予測閾値（0.5±この値でシグナル）
input bool     InpONNX_ConfirmOnly = true;      // ONNXは確認のみ（単独シグナルは不使用）

//--- ダッシュボード設定
input group "=== ダッシュボード設定 ==="
input bool     InpShowDashboard   = true;       // ダッシュボード表示
input int      InpDashboardX      = 10;         // ダッシュボードX位置
input int      InpDashboardY      = 30;         // ダッシュボードY位置

//+------------------------------------------------------------------+
//| 対象通貨ペア                                                      |
//+------------------------------------------------------------------+
string TradePairs[] = {
   "EURUSD", "GBPUSD", "USDJPY", "USDCHF", "AUDUSD", "USDCAD", "NZDUSD",
   "EURJPY", "GBPJPY", "AUDJPY", "CADJPY",
   "EURGBP", "AUDNZD", "GBPAUD", "EURAUD"
};

//+------------------------------------------------------------------+
//| グローバル変数                                                    |
//+------------------------------------------------------------------+
CVIXCalculator      *g_vixCalc;
CCurrencyStrength   *g_currStrength;
CStructureAnalysis  *g_structAnalysis[];
COrderBlockDetector *g_obDetector[];
CTrendLineManager   *g_trendLine[];
CMultiTimeframe     *g_mtfAnalysis[];
CTradeExecutor      *g_tradeExec;
CDashboard          *g_dashboard;
CRiskManager        *g_riskManager;
CONNXPredictor      *g_onnxPredictor;
CTrade              g_trade;

int g_pairCount;
datetime g_lastBarTime[];

//+------------------------------------------------------------------+
//| Expert initialization function                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   //--- 通貨ペア数を取得
   g_pairCount = ArraySize(TradePairs);
   
   //--- 配列のリサイズ
   ArrayResize(g_structAnalysis, g_pairCount);
   ArrayResize(g_obDetector, g_pairCount);
   ArrayResize(g_trendLine, g_pairCount);
   ArrayResize(g_mtfAnalysis, g_pairCount);
   ArrayResize(g_lastBarTime, g_pairCount);
   
   //--- リスクマネージャーの初期化
   g_riskManager = new CRiskManager();
   g_riskManager.Init(InpMagicNumber, InpRiskPercent);
   g_riskManager.SetDDLevels(InpDD_Level1, InpDD_Level2, InpDD_Level3,
                              InpDD_RiskMult1, InpDD_RiskMult2, InpDD_RiskMult3);
   g_riskManager.SetATRFilter(InpATR_Period, InpATR_LowThreshold, 0.01);
   g_riskManager.SetSummerFilter(InpSummer_FilterOn, InpSummer_StartMonth, 
                                  InpSummer_EndMonth, InpSummer_RiskMult);
   g_riskManager.SetMaxHoldingTime(InpMaxHoldingMinutes);
   g_riskManager.SetMaxConsecutiveLosses(InpMaxConsecLosses);
   
   //--- VIX計算クラスの初期化
   g_vixCalc = new CVIXCalculator(InpVIX_Period);
   if(!g_vixCalc.Init())
   {
      Print("VIX Calculator initialization failed");
      return INIT_FAILED;
   }
   
   //--- 通貨強弱クラスの初期化
   g_currStrength = new CCurrencyStrength(InpStrength_Period);
   if(!g_currStrength.Init())
   {
      Print("Currency Strength initialization failed");
      return INIT_FAILED;
   }
   
   //--- 各通貨ペアごとのクラスを初期化
   for(int i = 0; i < g_pairCount; i++)
   {
      //--- 構造分析
      g_structAnalysis[i] = new CStructureAnalysis(TradePairs[i], InpSwing_Lookback);
      if(!g_structAnalysis[i].Init())
      {
         PrintFormat("Structure Analysis initialization failed for %s", TradePairs[i]);
         return INIT_FAILED;
      }
      
      //--- オーダーブロック
      g_obDetector[i] = new COrderBlockDetector(TradePairs[i], InpOB_Lookback);
      if(!g_obDetector[i].Init())
      {
         PrintFormat("Order Block Detector initialization failed for %s", TradePairs[i]);
         return INIT_FAILED;
      }
      
      //--- トレンドライン
      g_trendLine[i] = new CTrendLineManager(TradePairs[i], InpSwing_Lookback);
      if(!g_trendLine[i].Init())
      {
         PrintFormat("Trend Line Manager initialization failed for %s", TradePairs[i]);
         return INIT_FAILED;
      }
      
      //--- MTF分析
      g_mtfAnalysis[i] = new CMultiTimeframe(TradePairs[i], InpTF_Higher1, InpTF_Higher2, InpTF_Higher3, InpSwing_Lookback);
      if(!g_mtfAnalysis[i].Init())
      {
         PrintFormat("MTF Analysis initialization failed for %s", TradePairs[i]);
         return INIT_FAILED;
      }
      
      g_lastBarTime[i] = 0;
   }
   
   //--- トレード実行クラスの初期化
   g_tradeExec = new CTradeExecutor(InpMagicNumber, InpFixedLotSize, InpRiskRewardRatio, 
                                     InpTrailingStart, InpTrailingStep, InpMaxSpread);
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   
   //--- ダッシュボードの初期化
   if(InpShowDashboard)
   {
      g_dashboard = new CDashboard(InpDashboardX, InpDashboardY);
      g_dashboard.Init(TradePairs, g_pairCount);
   }
   
   //--- ONNX予測の初期化
   g_onnxPredictor = new CONNXPredictor();
   if(InpONNX_Enabled)
   {
      if(!g_onnxPredictor.Init(InpONNX_ModelPath))
      {
         Print("ONNX Predictor initialization failed - continuing without ONNX");
         // 初期化に失敗してもEAは継続（ONNXなしで動作）
      }
      else
      {
         Print("ONNX Predictor initialized successfully");
      }
   }
   
   //--- 起動時の状態表示
   PrintFormat("=== MultiCurrency 5M MTF EA v1.03 ===");
   PrintFormat("Risk Management: DD-based adjustment enabled");
   PrintFormat("ATR Filter: %s", InpATR_FilterOn ? "ON" : "OFF");
   PrintFormat("Summer Filter: %s (Month %d-%d)", 
               InpSummer_FilterOn ? "ON" : "OFF", InpSummer_StartMonth, InpSummer_EndMonth);
   PrintFormat("Max Holding Time: %d minutes", InpMaxHoldingMinutes);
   PrintFormat("ONNX Prediction: %s (Threshold: %.2f)", 
               InpONNX_Enabled && g_onnxPredictor.IsInitialized() ? "ON" : "OFF", InpONNX_Threshold);
   PrintFormat("Current DD: %.2f%%, Adjusted Risk: %.2f%%", 
               g_riskManager.GetCurrentDrawdown(), g_riskManager.GetAdjustedRiskPercent());
   
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   //--- オブジェクトの解放
   if(g_vixCalc != NULL) { delete g_vixCalc; g_vixCalc = NULL; }
   if(g_currStrength != NULL) { delete g_currStrength; g_currStrength = NULL; }
   if(g_tradeExec != NULL) { delete g_tradeExec; g_tradeExec = NULL; }
   if(g_dashboard != NULL) { delete g_dashboard; g_dashboard = NULL; }
   if(g_riskManager != NULL) { delete g_riskManager; g_riskManager = NULL; }
   if(g_onnxPredictor != NULL) { g_onnxPredictor.Deinit(); delete g_onnxPredictor; g_onnxPredictor = NULL; }
   
   for(int i = 0; i < g_pairCount; i++)
   {
      if(g_structAnalysis[i] != NULL) { delete g_structAnalysis[i]; g_structAnalysis[i] = NULL; }
      if(g_obDetector[i] != NULL) { delete g_obDetector[i]; g_obDetector[i] = NULL; }
      if(g_trendLine[i] != NULL) { delete g_trendLine[i]; g_trendLine[i] = NULL; }
      if(g_mtfAnalysis[i] != NULL) { delete g_mtfAnalysis[i]; g_mtfAnalysis[i] = NULL; }
   }
   
   //--- チャートオブジェクトのクリア
   ObjectsDeleteAll(0, "Dashboard_");
   ObjectsDeleteAll(0, "TL_");
   ObjectsDeleteAll(0, "OB_");
   
   Print("MultiCurrency 5M MTF EA deinitialized");
}

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   //--- トレード無効の場合
   if(!InpEnableTrading) return;
   
   //--- リスクマネージャーの更新
   g_riskManager.UpdateTradeStats();
   
   //--- 保有時間制限チェック
   if(InpTimeLimit_On)
   {
      g_riskManager.CheckHoldingTimeLimit();
   }
   
   //--- グローバルデータの更新
   UpdateGlobalData();
   
   //--- ダッシュボードの更新
   if(InpShowDashboard && g_dashboard != NULL)
   {
      UpdateDashboard();
   }
   
   //--- リカバリーモード中はトレード控えめ
   if(g_riskManager.IsRecoveryMode())
   {
      //--- リカバリーモード中は新規エントリーを制限（既存ポジションの管理のみ）
      ManagePositions();
      return;
   }
   
   //--- 各通貨ペアを処理
   for(int i = 0; i < g_pairCount; i++)
   {
      ProcessPair(i);
   }
   
   //--- 保有ポジションの管理（トレーリングストップなど）
   ManagePositions();
}

//+------------------------------------------------------------------+
//| グローバルデータの更新                                            |
//+------------------------------------------------------------------+
void UpdateGlobalData()
{
   //--- VIXの更新
   if(g_vixCalc != NULL)
   {
      g_vixCalc.Update();
   }
   
   //--- 通貨強弱の更新
   if(g_currStrength != NULL)
   {
      g_currStrength.Update();
   }
}

//+------------------------------------------------------------------+
//| ダッシュボードの更新                                              |
//+------------------------------------------------------------------+
void UpdateDashboard()
{
   if(g_dashboard == NULL) return;
   
   //--- VIX情報
   double vixValue = g_vixCalc.GetVIXValue();
   int vixTrend = g_vixCalc.GetVIXTrend();
   bool vixFilter = g_vixCalc.IsFilterPassed(InpVIX_Threshold);
   
   g_dashboard.SetVIXData(vixValue, vixTrend, vixFilter);
   
   //--- 通貨強弱情報
   double strengths[8];
   string currencies[8] = {"USD", "EUR", "GBP", "JPY", "AUD", "CAD", "NZD", "CHF"};
   for(int i = 0; i < 8; i++)
   {
      strengths[i] = g_currStrength.GetStrength(currencies[i]);
   }
   g_dashboard.SetCurrencyStrength(currencies, strengths);
   
   //--- ポジション情報
   g_dashboard.UpdatePositions(InpMagicNumber);
   
   //--- トレード統計
   g_dashboard.UpdateTradeStats(InpMagicNumber);
   
   //--- 描画
   g_dashboard.Draw();
}

//+------------------------------------------------------------------+
//| 通貨ペアの処理                                                    |
//+------------------------------------------------------------------+
void ProcessPair(int pairIndex)
{
   string symbol = TradePairs[pairIndex];
   
   //--- 新しいバーのチェック（5分足）
   datetime currentBarTime = iTime(symbol, PERIOD_M5, 0);
   if(currentBarTime == g_lastBarTime[pairIndex]) return;
   g_lastBarTime[pairIndex] = currentBarTime;
   
   //--- 既にポジションを持っている場合はスキップ
   if(g_tradeExec.HasPosition(symbol)) return;
   
   //--- スプレッドチェック
   double spread = SymbolInfoInteger(symbol, SYMBOL_SPREAD);
   if(spread > InpMaxSpread) return;
   
   //--- ATRフィルター（低ボラティリティはスキップ）
   if(InpATR_FilterOn)
   {
      if(!g_riskManager.CheckATRFilter(symbol, PERIOD_M5))
      {
         return;  // 低ボラティリティ
      }
   }
   
   //--- 夏季＋低VIX＋低ATRの組み合わせでスキップ
   if(g_riskManager.IsInSummerPeriod())
   {
      double atr = g_riskManager.GetATRValue(symbol, PERIOD_M5);
      double vix = g_vixCalc.GetVIXValue();
      
      //--- 夏季で低ボラ＋VIX低下中は完全スキップ
      if(atr < InpATR_LowThreshold * 1.5 && g_vixCalc.GetVIXTrend() <= 0)
      {
         return;
      }
   }
   
   //--- 各分析クラスの更新
   g_structAnalysis[pairIndex].Update();
   g_obDetector[pairIndex].Update();
   g_trendLine[pairIndex].Update();
   g_mtfAnalysis[pairIndex].Update();
   
   //--- エントリーシグナルのチェック
   int signal = CheckEntrySignal(pairIndex);
   
   if(signal != 0)
   {
      ExecuteEntry(pairIndex, signal);
   }
}

//+------------------------------------------------------------------+
//| エントリーシグナルのチェック                                      |
//+------------------------------------------------------------------+
int CheckEntrySignal(int pairIndex)
{
   string symbol = TradePairs[pairIndex];
   
   //=== フィルター条件 ===
   
   //--- 1. VIXフィルター
   if(InpVIX_FilterOn)
   {
      if(!g_vixCalc.IsFilterPassed(InpVIX_Threshold))
         return 0;
   }
   
   //--- 2. 通貨強弱フィルター
   if(InpStrength_FilterOn)
   {
      if(!CheckCurrencyStrengthFilter(symbol))
         return 0;
   }
   
   //--- 3. MTFフィルター（上位足のトレンド方向の一致）
   int mtfBias = 0;
   if(InpMTF_FilterOn)
   {
      mtfBias = g_mtfAnalysis[pairIndex].GetTrendBias();
      if(mtfBias == 0) return 0;  // トレンドが明確でない
   }
   
   //=== エントリートリガー ===
   
   int signal = 0;
   
   //--- BOS/CHoCH検出
   int structureSignal = g_structAnalysis[pairIndex].GetSignal();
   
   //--- オーダーブロックへの戻り
   int obSignal = g_obDetector[pairIndex].GetSignal();
   
   //--- トレンドラインブレイク/タッチ
   int tlSignal = g_trendLine[pairIndex].GetSignal();
   
   //--- シグナルの組み合わせ
   // 構造シグナル + (オーダーブロック OR トレンドライン)
   if(structureSignal != 0)
   {
      if(obSignal == structureSignal || tlSignal == structureSignal)
      {
         signal = structureSignal;
      }
   }
   
   //--- MTFバイアスとの一致確認
   if(InpMTF_FilterOn && signal != 0)
   {
      if(signal != mtfBias) signal = 0;
   }
   
   //--- ONNX予測によるフィルタリング/確認
   if(InpONNX_Enabled && g_onnxPredictor != NULL && g_onnxPredictor.IsInitialized())
   {
      int onnxSignal = g_onnxPredictor.GetPredictedDirection(symbol, InpONNX_Threshold);
      
      if(InpONNX_ConfirmOnly)
      {
         //--- ONNX確認モード：既存シグナルをONNXで確認
         if(signal != 0 && onnxSignal != 0)
         {
            //--- ONNXが反対方向を予測した場合、シグナルをキャンセル
            if(signal != onnxSignal)
            {
               PrintFormat("[ONNX] %s: Signal cancelled (PA:%s, ONNX:%s)", 
                           symbol, signal > 0 ? "BUY" : "SELL", onnxSignal > 0 ? "BUY" : "SELL");
               signal = 0;
            }
            else
            {
               PrintFormat("[ONNX] %s: Signal confirmed (Direction:%s, Prob:%.2f)", 
                           symbol, signal > 0 ? "BUY" : "SELL", g_onnxPredictor.GetLastPrediction());
            }
         }
      }
      else
      {
         //--- ONNX単独モード：ONNXシグナルを優先使用
         if(onnxSignal != 0)
         {
            signal = onnxSignal;
            PrintFormat("[ONNX] %s: Using ONNX signal (Direction:%s, Prob:%.2f)", 
                        symbol, signal > 0 ? "BUY" : "SELL", g_onnxPredictor.GetLastPrediction());
         }
      }
   }
   
   //--- コントラリアンモード：シグナルを逆転
   if(signal != 0)
   {
      signal = -signal;  // Buy → Sell, Sell → Buy
   }
   
   return signal;
}

//+------------------------------------------------------------------+
//| 通貨強弱フィルターのチェック                                      |
//+------------------------------------------------------------------+
bool CheckCurrencyStrengthFilter(string symbol)
{
   //--- 通貨ペアから基軸通貨と決済通貨を取得
   string baseCurrency = StringSubstr(symbol, 0, 3);
   string quoteCurrency = StringSubstr(symbol, 3, 3);
   
   //--- 各通貨の強弱を取得
   double baseStrength = g_currStrength.GetStrength(baseCurrency);
   double quoteStrength = g_currStrength.GetStrength(quoteCurrency);
   
   //--- 強弱差の計算
   double diff = MathAbs(baseStrength - quoteStrength);
   
   //--- 最小強弱差のチェック
   if(diff < InpStrength_MinDiff) return false;
   
   //--- モメンタム（強弱の変化速度）のチェック
   double baseMomentum = g_currStrength.GetMomentum(baseCurrency);
   double quoteMomentum = g_currStrength.GetMomentum(quoteCurrency);
   
   //--- 乖離方向とモメンタム方向の一致
   if(baseStrength > quoteStrength)
   {
      // 基軸通貨が強い → Buy方向が有利
      // モメンタムも順方向であること
      if(baseMomentum < 0 && quoteMomentum > 0) return false;
   }
   else
   {
      // 決済通貨が強い → Sell方向が有利
      if(baseMomentum > 0 && quoteMomentum < 0) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| ロットサイズの計算（リスク調整付き）                              |
//+------------------------------------------------------------------+
double CalculateLotSize(string symbol, double slDistance)
{
   double lot = InpFixedLotSize;
   
   if(InpLotMode == LOT_MODE_RISK_PERCENT)
   {
      //--- ドローダウン・連敗・夏季を考慮した調整済みリスク%を取得
      double adjustedRisk = g_riskManager.GetAdjustedRiskPercent();
      
      //--- リスク%ベースでロットを計算
      double balance = AccountInfoDouble(ACCOUNT_BALANCE);
      double riskAmount = balance * adjustedRisk / 100.0;
      
      //--- 1ロットあたりのピップ価値を計算
      double tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      
      if(tickSize > 0 && slDistance > 0)
      {
         //--- SL距離をティック数に変換
         double slTicks = slDistance / tickSize;
         
         //--- SLにヒットした場合の損失額から逆算
         double riskPerLot = slTicks * tickValue;
         
         if(riskPerLot > 0)
         {
            lot = riskAmount / riskPerLot;
         }
      }
   }
   
   //--- ロットの正規化
   double minLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   
   lot = MathMax(minLot, lot);
   lot = MathMin(maxLot, lot);
   lot = MathFloor(lot / lotStep) * lotStep;
   
   return NormalizeDouble(lot, 2);
}

//+------------------------------------------------------------------+
//| エントリーの実行                                                  |
//+------------------------------------------------------------------+
void ExecuteEntry(int pairIndex, int signal)
{
   string symbol = TradePairs[pairIndex];
   
   //--- コントラリアンモード：元のシグナル方向のSL/TP位置を取得してから入れ替える
   //--- signalは既に逆転済み（元がBuy→signal=-1、元がSell→signal=+1）
   //--- 元のシグナル方向は-signal
   int originalSignal = -signal;
   
   //--- 元のシグナル方向でのSL位置を取得（これが逆取引のTP位置になる）
   double originalSL = g_structAnalysis[pairIndex].GetStructureSL(originalSignal);
   if(originalSL <= 0) return;
   
   //--- エントリー価格
   double entryPrice = (signal > 0) ? SymbolInfoDouble(symbol, SYMBOL_ASK) 
                                    : SymbolInfoDouble(symbol, SYMBOL_BID);
   
   //--- 元のSL距離を計算
   double originalSLDistance = MathAbs(entryPrice - originalSL);
   
   //--- 元のTP位置を計算（元のシグナル方向にRR倍）
   double originalTPDistance = originalSLDistance * InpRiskRewardRatio;
   double originalTP = (originalSignal > 0) ? entryPrice + originalTPDistance 
                                            : entryPrice - originalTPDistance;
   
   //--- コントラリアンモード：TP/SLを入れ替え
   //--- 元のSL → 新しいTP（近い方）
   //--- 元のTP → 新しいSL（遠い方）
   double tpPrice = originalSL;   // 元のSL位置がTPに
   double slPrice = originalTP;   // 元のTP位置がSLに
   
   //--- SLの位置が正しいか検証
   if(signal > 0 && slPrice >= entryPrice)
   {
      //--- BUYなのにSLがエントリーより上 → 調整
      double tpDist = MathAbs(entryPrice - tpPrice);
      slPrice = entryPrice - (tpDist * InpRiskRewardRatio);
   }
   if(signal < 0 && slPrice <= entryPrice)
   {
      //--- SELLなのにSLがエントリーより下 → 調整
      double tpDist = MathAbs(entryPrice - tpPrice);
      slPrice = entryPrice + (tpDist * InpRiskRewardRatio);
   }
   
   //--- TP位置も検証
   if(signal > 0 && tpPrice <= entryPrice)
   {
      PrintFormat("[SKIP] %s BUY: Invalid TP (TP:%.5f <= Entry:%.5f)", symbol, tpPrice, entryPrice);
      return;
   }
   if(signal < 0 && tpPrice >= entryPrice)
   {
      PrintFormat("[SKIP] %s SELL: Invalid TP (TP:%.5f >= Entry:%.5f)", symbol, tpPrice, entryPrice);
      return;
   }
   
   //--- 最終検証
   if(signal > 0 && slPrice >= entryPrice)
   {
      PrintFormat("[SKIP] %s BUY: Invalid SL after adjustment (SL:%.5f >= Entry:%.5f)", symbol, slPrice, entryPrice);
      return;
   }
   if(signal < 0 && slPrice <= entryPrice)
   {
      PrintFormat("[SKIP] %s SELL: Invalid SL after adjustment (SL:%.5f <= Entry:%.5f)", symbol, slPrice, entryPrice);
      return;
   }
   
   //--- ロットサイズの計算（リスク調整付き）
   double slDistance = MathAbs(entryPrice - slPrice);
   double lotSize = CalculateLotSize(symbol, slDistance);
   
   //--- 発注実行
   g_tradeExec.OpenPosition(symbol, signal, lotSize, slPrice, tpPrice);
   
   //--- 詳細ログ
   double currentDD = g_riskManager.GetCurrentDrawdown();
   double adjRisk = g_riskManager.GetAdjustedRiskPercent();
   bool isSummer = g_riskManager.IsInSummerPeriod();
   
   PrintFormat("[ENTRY] %s %s Entry:%.5f SL:%.5f TP:%.5f Lot:%.2f", 
               symbol, (signal > 0 ? "BUY" : "SELL"), entryPrice, slPrice, tpPrice, lotSize);
   PrintFormat("        DD:%.2f%% AdjRisk:%.2f%% Summer:%s ConsecLoss:%d", 
               currentDD, adjRisk, isSummer ? "Yes" : "No", g_riskManager.GetConsecutiveLosses());
}

//+------------------------------------------------------------------+
//| ポジション管理                                                    |
//+------------------------------------------------------------------+
void ManagePositions()
{
   g_tradeExec.ManageTrailingStop();
}

//+------------------------------------------------------------------+
//| チャートイベント処理                                              |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   //--- ダッシュボードのイベント処理（必要に応じて）
   if(g_dashboard != NULL)
   {
      g_dashboard.OnEvent(id, lparam, dparam, sparam);
   }
}
//+------------------------------------------------------------------+
