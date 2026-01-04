//+------------------------------------------------------------------+
//|                                           TrendLineManager.mqh   |
//|                              トレンドライン描画・ブレイク検出     |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//+------------------------------------------------------------------+
//| トレンドライン構造体                                              |
//+------------------------------------------------------------------+
struct TrendLine
{
   datetime          startTime;      // 開始時間
   double            startPrice;     // 開始価格
   datetime          endTime;        // 終了時間
   double            endPrice;       // 終了価格
   int               direction;      // 1=上昇TL, -1=下降TL
   bool              isActive;       // アクティブかどうか
   bool              isBroken;       // ブレイク済みかどうか
   string            objName;        // オブジェクト名
};

//+------------------------------------------------------------------+
//| トレンドライン管理クラス                                          |
//+------------------------------------------------------------------+
class CTrendLineManager
{
private:
   string            m_symbol;        // シンボル
   ENUM_TIMEFRAMES   m_timeframe;     // タイムフレーム
   int               m_lookback;      // 検出期間
   
   //--- トレンドラインリスト
   TrendLine         m_trendLines[];
   int               m_maxLines;      // 最大保持数
   
   //--- スイングポイント（内部計算用）
   double            m_swingHighs[];
   double            m_swingLows[];
   datetime          m_swingHighTimes[];
   datetime          m_swingLowTimes[];
   
   //--- 価格データ
   double            m_highs[];
   double            m_lows[];
   double            m_closes[];
   datetime          m_times[];
   
   //--- 最新シグナル
   int               m_lastSignal;
   datetime          m_lastSignalTime;

public:
                     CTrendLineManager(string symbol, int lookback = 10, ENUM_TIMEFRAMES tf = PERIOD_M5);
                    ~CTrendLineManager();
   
   bool              Init();
   void              Update();
   int               GetSignal();
   void              DrawTrendLines();
   
private:
   void              DetectSwingPoints();
   void              CreateTrendLines();
   void              CheckTrendLineBreaks();
   double            GetTrendLinePrice(TrendLine &line, datetime time);
   bool              IsSwingHigh(int index);
   bool              IsSwingLow(int index);
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CTrendLineManager::CTrendLineManager(string symbol, int lookback, ENUM_TIMEFRAMES tf)
{
   m_symbol = symbol;
   m_timeframe = tf;
   m_lookback = lookback;
   m_maxLines = 4;  // 上昇TL2本、下降TL2本
   m_lastSignal = 0;
   m_lastSignalTime = 0;
   
   ArrayResize(m_trendLines, 0);
   ArrayResize(m_swingHighs, 0);
   ArrayResize(m_swingLows, 0);
   ArrayResize(m_swingHighTimes, 0);
   ArrayResize(m_swingLowTimes, 0);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CTrendLineManager::~CTrendLineManager()
{
   //--- オブジェクトのクリア
   for(int i = 0; i < ArraySize(m_trendLines); i++)
   {
      ObjectDelete(0, m_trendLines[i].objName);
   }
   
   ArrayFree(m_trendLines);
   ArrayFree(m_swingHighs);
   ArrayFree(m_swingLows);
   ArrayFree(m_swingHighTimes);
   ArrayFree(m_swingLowTimes);
   ArrayFree(m_highs);
   ArrayFree(m_lows);
   ArrayFree(m_closes);
   ArrayFree(m_times);
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool CTrendLineManager::Init()
{
   if(!SymbolSelect(m_symbol, true))
   {
      PrintFormat("TrendLineManager: Symbol %s not found", m_symbol);
      return false;
   }
   
   Update();
   return true;
}

//+------------------------------------------------------------------+
//| 更新                                                              |
//+------------------------------------------------------------------+
void CTrendLineManager::Update()
{
   int barsNeeded = m_lookback * 10;
   
   ArraySetAsSeries(m_highs, true);
   ArraySetAsSeries(m_lows, true);
   ArraySetAsSeries(m_closes, true);
   ArraySetAsSeries(m_times, true);
   
   if(CopyHigh(m_symbol, m_timeframe, 0, barsNeeded, m_highs) < barsNeeded) return;
   if(CopyLow(m_symbol, m_timeframe, 0, barsNeeded, m_lows) < barsNeeded) return;
   if(CopyClose(m_symbol, m_timeframe, 0, barsNeeded, m_closes) < barsNeeded) return;
   if(CopyTime(m_symbol, m_timeframe, 0, barsNeeded, m_times) < barsNeeded) return;
   
   //--- スイングポイントの検出
   DetectSwingPoints();
   
   //--- トレンドラインの作成
   CreateTrendLines();
   
   //--- ブレイクのチェック
   CheckTrendLineBreaks();
}

//+------------------------------------------------------------------+
//| スイングポイントの検出                                            |
//+------------------------------------------------------------------+
void CTrendLineManager::DetectSwingPoints()
{
   ArrayResize(m_swingHighs, 0);
   ArrayResize(m_swingLows, 0);
   ArrayResize(m_swingHighTimes, 0);
   ArrayResize(m_swingLowTimes, 0);
   
   int dataSize = ArraySize(m_highs);
   
   for(int i = m_lookback; i < dataSize - m_lookback; i++)
   {
      if(IsSwingHigh(i))
      {
         int size = ArraySize(m_swingHighs);
         ArrayResize(m_swingHighs, size + 1);
         ArrayResize(m_swingHighTimes, size + 1);
         m_swingHighs[size] = m_highs[i];
         m_swingHighTimes[size] = m_times[i];
      }
      
      if(IsSwingLow(i))
      {
         int size = ArraySize(m_swingLows);
         ArrayResize(m_swingLows, size + 1);
         ArrayResize(m_swingLowTimes, size + 1);
         m_swingLows[size] = m_lows[i];
         m_swingLowTimes[size] = m_times[i];
      }
   }
}

//+------------------------------------------------------------------+
//| スイング高値の判定                                                |
//+------------------------------------------------------------------+
bool CTrendLineManager::IsSwingHigh(int index)
{
   double currentHigh = m_highs[index];
   
   for(int i = 1; i <= m_lookback; i++)
   {
      if(m_highs[index + i] >= currentHigh) return false;
      if(index - i >= 0 && m_highs[index - i] >= currentHigh) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| スイング安値の判定                                                |
//+------------------------------------------------------------------+
bool CTrendLineManager::IsSwingLow(int index)
{
   double currentLow = m_lows[index];
   
   for(int i = 1; i <= m_lookback; i++)
   {
      if(m_lows[index + i] <= currentLow) return false;
      if(index - i >= 0 && m_lows[index - i] <= currentLow) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| トレンドラインの作成                                              |
//+------------------------------------------------------------------+
void CTrendLineManager::CreateTrendLines()
{
   //--- 古いラインをクリア
   for(int i = 0; i < ArraySize(m_trendLines); i++)
   {
      ObjectDelete(0, m_trendLines[i].objName);
   }
   ArrayResize(m_trendLines, 0);
   
   int highCount = ArraySize(m_swingHighs);
   int lowCount = ArraySize(m_swingLows);
   
   //--- 上昇トレンドライン（スイング安値を結ぶ）
   if(lowCount >= 2)
   {
      //--- 直近2つのスイング安値を結ぶ
      TrendLine upLine;
      upLine.startTime = m_swingLowTimes[1];
      upLine.startPrice = m_swingLows[1];
      upLine.endTime = m_swingLowTimes[0];
      upLine.endPrice = m_swingLows[0];
      upLine.direction = 1;  // 上昇TL
      upLine.isActive = true;
      upLine.isBroken = false;
      upLine.objName = StringFormat("TL_%s_UP_%d", m_symbol, (int)m_swingLowTimes[0]);
      
      //--- 上昇しているラインのみ有効
      if(upLine.endPrice > upLine.startPrice)
      {
         int size = ArraySize(m_trendLines);
         ArrayResize(m_trendLines, size + 1);
         m_trendLines[size] = upLine;
      }
   }
   
   //--- 下降トレンドライン（スイング高値を結ぶ）
   if(highCount >= 2)
   {
      //--- 直近2つのスイング高値を結ぶ
      TrendLine downLine;
      downLine.startTime = m_swingHighTimes[1];
      downLine.startPrice = m_swingHighs[1];
      downLine.endTime = m_swingHighTimes[0];
      downLine.endPrice = m_swingHighs[0];
      downLine.direction = -1;  // 下降TL
      downLine.isActive = true;
      downLine.isBroken = false;
      downLine.objName = StringFormat("TL_%s_DOWN_%d", m_symbol, (int)m_swingHighTimes[0]);
      
      //--- 下降しているラインのみ有効
      if(downLine.endPrice < downLine.startPrice)
      {
         int size = ArraySize(m_trendLines);
         ArrayResize(m_trendLines, size + 1);
         m_trendLines[size] = downLine;
      }
   }
}

//+------------------------------------------------------------------+
//| トレンドラインの現在価格を取得                                    |
//+------------------------------------------------------------------+
double CTrendLineManager::GetTrendLinePrice(TrendLine &line, datetime time)
{
   if(line.endTime == line.startTime) return line.endPrice;
   
   //--- 傾きを計算
   double slope = (line.endPrice - line.startPrice) / (double)(line.endTime - line.startTime);
   
   //--- 現在時間でのライン価格
   double price = line.startPrice + slope * (double)(time - line.startTime);
   
   return price;
}

//+------------------------------------------------------------------+
//| トレンドラインブレイクのチェック                                  |
//+------------------------------------------------------------------+
void CTrendLineManager::CheckTrendLineBreaks()
{
   m_lastSignal = 0;
   
   double currentClose = m_closes[0];
   double prevClose = m_closes[1];
   datetime currentTime = m_times[0];
   datetime prevTime = m_times[1];
   
   for(int i = 0; i < ArraySize(m_trendLines); i++)
   {
      if(!m_trendLines[i].isActive || m_trendLines[i].isBroken) continue;
      
      //--- 現在バーと前バーでのライン価格
      double currentLinePrice = GetTrendLinePrice(m_trendLines[i], currentTime);
      double prevLinePrice = GetTrendLinePrice(m_trendLines[i], prevTime);
      
      if(m_trendLines[i].direction == 1)
      {
         //--- 上昇トレンドライン
         //--- 下にブレイク = Sell シグナル
         if(prevClose >= prevLinePrice && currentClose < currentLinePrice)
         {
            m_lastSignal = -1;
            m_lastSignalTime = currentTime;
            m_trendLines[i].isBroken = true;
         }
         //--- ラインにタッチして反発 = Buy シグナル
         else if(m_lows[0] <= currentLinePrice * 1.001 && currentClose > currentLinePrice)
         {
            m_lastSignal = 1;
            m_lastSignalTime = currentTime;
         }
      }
      else
      {
         //--- 下降トレンドライン
         //--- 上にブレイク = Buy シグナル
         if(prevClose <= prevLinePrice && currentClose > currentLinePrice)
         {
            m_lastSignal = 1;
            m_lastSignalTime = currentTime;
            m_trendLines[i].isBroken = true;
         }
         //--- ラインにタッチして反発 = Sell シグナル
         else if(m_highs[0] >= currentLinePrice * 0.999 && currentClose < currentLinePrice)
         {
            m_lastSignal = -1;
            m_lastSignalTime = currentTime;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| シグナルの取得                                                    |
//+------------------------------------------------------------------+
int CTrendLineManager::GetSignal()
{
   //--- シグナルが最新バーで発生したかチェック
   if(m_lastSignalTime != m_times[0]) return 0;
   
   return m_lastSignal;
}

//+------------------------------------------------------------------+
//| トレンドラインの描画                                              |
//+------------------------------------------------------------------+
void CTrendLineManager::DrawTrendLines()
{
   for(int i = 0; i < ArraySize(m_trendLines); i++)
   {
      if(!m_trendLines[i].isActive) continue;
      
      string objName = m_trendLines[i].objName;
      
      //--- 既存のオブジェクトを削除
      ObjectDelete(0, objName);
      
      //--- トレンドラインを描画
      color lineColor = (m_trendLines[i].direction > 0) ? clrLimeGreen : clrRed;
      if(m_trendLines[i].isBroken)
         lineColor = clrGray;
      
      ObjectCreate(0, objName, OBJ_TREND, 0,
                   m_trendLines[i].startTime, m_trendLines[i].startPrice,
                   m_trendLines[i].endTime, m_trendLines[i].endPrice);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, lineColor);
      ObjectSetInteger(0, objName, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, objName, OBJPROP_RAY_RIGHT, true);
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
   }
}
//+------------------------------------------------------------------+

