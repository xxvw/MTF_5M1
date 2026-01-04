//+------------------------------------------------------------------+
//|                                           StructureAnalysis.mqh  |
//|                      スイングH/L検出、BOS/CHoCH判定               |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//+------------------------------------------------------------------+
//| スイングポイント構造体                                            |
//+------------------------------------------------------------------+
struct SwingPoint
{
   datetime          time;        // 時間
   double            price;       // 価格
   int               barIndex;    // バーインデックス
   bool              isHigh;      // 高値かどうか
   bool              isValid;     // 有効かどうか
};

//+------------------------------------------------------------------+
//| 構造シグナル列挙型                                                |
//+------------------------------------------------------------------+
enum ENUM_STRUCTURE_SIGNAL
{
   STRUCT_NONE = 0,        // シグナルなし
   STRUCT_BOS_BULLISH = 1, // BOS（上昇継続）
   STRUCT_BOS_BEARISH = -1,// BOS（下降継続）
   STRUCT_CHOCH_BULLISH = 2,  // CHoCH（下降→上昇転換）
   STRUCT_CHOCH_BEARISH = -2  // CHoCH（上昇→下降転換）
};

//+------------------------------------------------------------------+
//| 構造分析クラス                                                    |
//+------------------------------------------------------------------+
class CStructureAnalysis
{
private:
   string            m_symbol;        // シンボル
   ENUM_TIMEFRAMES   m_timeframe;     // タイムフレーム
   int               m_lookback;      // 検出期間
   
   //--- スイングポイント
   SwingPoint        m_swingHighs[];  // スイング高値リスト
   SwingPoint        m_swingLows[];   // スイング安値リスト
   int               m_maxSwings;     // 最大保持数
   
   //--- 現在のトレンド
   int               m_currentTrend;  // 1=上昇, -1=下降, 0=不明
   
   //--- 最新の構造シグナル
   ENUM_STRUCTURE_SIGNAL m_lastSignal;
   datetime          m_lastSignalTime;
   
   //--- 価格データ
   double            m_highs[];
   double            m_lows[];
   double            m_closes[];
   datetime          m_times[];

public:
                     CStructureAnalysis(string symbol, int lookback = 10, ENUM_TIMEFRAMES tf = PERIOD_M5);
                    ~CStructureAnalysis();
   
   bool              Init();
   void              Update();
   int               GetSignal();
   int               GetTrend()          { return m_currentTrend; }
   double            GetStructureSL(int direction);
   double            GetLastSwingHigh();
   double            GetLastSwingLow();
   
private:
   void              DetectSwingPoints();
   bool              IsSwingHigh(int index);
   bool              IsSwingLow(int index);
   void              AnalyzeStructure();
   void              AddSwingHigh(datetime time, double price, int barIndex);
   void              AddSwingLow(datetime time, double price, int barIndex);
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CStructureAnalysis::CStructureAnalysis(string symbol, int lookback, ENUM_TIMEFRAMES tf)
{
   m_symbol = symbol;
   m_timeframe = tf;
   m_lookback = lookback;
   m_maxSwings = 20;
   m_currentTrend = 0;
   m_lastSignal = STRUCT_NONE;
   m_lastSignalTime = 0;
   
   ArrayResize(m_swingHighs, 0);
   ArrayResize(m_swingLows, 0);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CStructureAnalysis::~CStructureAnalysis()
{
   ArrayFree(m_swingHighs);
   ArrayFree(m_swingLows);
   ArrayFree(m_highs);
   ArrayFree(m_lows);
   ArrayFree(m_closes);
   ArrayFree(m_times);
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool CStructureAnalysis::Init()
{
   if(!SymbolSelect(m_symbol, true))
   {
      PrintFormat("StructureAnalysis: Symbol %s not found", m_symbol);
      return false;
   }
   
   Update();
   return true;
}

//+------------------------------------------------------------------+
//| 更新                                                              |
//+------------------------------------------------------------------+
void CStructureAnalysis::Update()
{
   int barsNeeded = m_lookback * 10;  // 十分なバー数
   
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
   
   //--- 構造分析
   AnalyzeStructure();
}

//+------------------------------------------------------------------+
//| スイングポイントの検出                                            |
//+------------------------------------------------------------------+
void CStructureAnalysis::DetectSwingPoints()
{
   //--- リセット
   ArrayResize(m_swingHighs, 0);
   ArrayResize(m_swingLows, 0);
   
   int dataSize = ArraySize(m_highs);
   
   //--- 左右のバーと比較してスイングポイントを検出
   for(int i = m_lookback; i < dataSize - m_lookback; i++)
   {
      if(IsSwingHigh(i))
      {
         AddSwingHigh(m_times[i], m_highs[i], i);
      }
      
      if(IsSwingLow(i))
      {
         AddSwingLow(m_times[i], m_lows[i], i);
      }
   }
}

//+------------------------------------------------------------------+
//| スイング高値の判定                                                |
//+------------------------------------------------------------------+
bool CStructureAnalysis::IsSwingHigh(int index)
{
   double currentHigh = m_highs[index];
   
   //--- 左側のバーと比較
   for(int i = 1; i <= m_lookback; i++)
   {
      if(m_highs[index + i] >= currentHigh) return false;
   }
   
   //--- 右側のバーと比較
   for(int i = 1; i <= m_lookback; i++)
   {
      if(index - i < 0) break;
      if(m_highs[index - i] >= currentHigh) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| スイング安値の判定                                                |
//+------------------------------------------------------------------+
bool CStructureAnalysis::IsSwingLow(int index)
{
   double currentLow = m_lows[index];
   
   //--- 左側のバーと比較
   for(int i = 1; i <= m_lookback; i++)
   {
      if(m_lows[index + i] <= currentLow) return false;
   }
   
   //--- 右側のバーと比較
   for(int i = 1; i <= m_lookback; i++)
   {
      if(index - i < 0) break;
      if(m_lows[index - i] <= currentLow) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| スイング高値の追加                                                |
//+------------------------------------------------------------------+
void CStructureAnalysis::AddSwingHigh(datetime time, double price, int barIndex)
{
   int size = ArraySize(m_swingHighs);
   ArrayResize(m_swingHighs, size + 1);
   
   m_swingHighs[size].time = time;
   m_swingHighs[size].price = price;
   m_swingHighs[size].barIndex = barIndex;
   m_swingHighs[size].isHigh = true;
   m_swingHighs[size].isValid = true;
   
   //--- 最大数を超えたら古いものを削除
   if(ArraySize(m_swingHighs) > m_maxSwings)
   {
      for(int i = 0; i < ArraySize(m_swingHighs) - 1; i++)
      {
         m_swingHighs[i] = m_swingHighs[i + 1];
      }
      ArrayResize(m_swingHighs, m_maxSwings);
   }
}

//+------------------------------------------------------------------+
//| スイング安値の追加                                                |
//+------------------------------------------------------------------+
void CStructureAnalysis::AddSwingLow(datetime time, double price, int barIndex)
{
   int size = ArraySize(m_swingLows);
   ArrayResize(m_swingLows, size + 1);
   
   m_swingLows[size].time = time;
   m_swingLows[size].price = price;
   m_swingLows[size].barIndex = barIndex;
   m_swingLows[size].isHigh = false;
   m_swingLows[size].isValid = true;
   
   //--- 最大数を超えたら古いものを削除
   if(ArraySize(m_swingLows) > m_maxSwings)
   {
      for(int i = 0; i < ArraySize(m_swingLows) - 1; i++)
      {
         m_swingLows[i] = m_swingLows[i + 1];
      }
      ArrayResize(m_swingLows, m_maxSwings);
   }
}

//+------------------------------------------------------------------+
//| 構造分析（BOS/CHoCH検出）                                         |
//+------------------------------------------------------------------+
void CStructureAnalysis::AnalyzeStructure()
{
   m_lastSignal = STRUCT_NONE;
   
   int highCount = ArraySize(m_swingHighs);
   int lowCount = ArraySize(m_swingLows);
   
   if(highCount < 2 || lowCount < 2) return;
   
   //--- 直近2つのスイング高値/安値を取得
   double lastHigh = m_swingHighs[highCount - 1].price;
   double prevHigh = m_swingHighs[highCount - 2].price;
   double lastLow = m_swingLows[lowCount - 1].price;
   double prevLow = m_swingLows[lowCount - 2].price;
   
   //--- 現在の価格
   double currentPrice = m_closes[0];
   
   //--- トレンド判定（HH/HL = 上昇、LH/LL = 下降）
   bool isHH = (lastHigh > prevHigh);
   bool isHL = (lastLow > prevLow);
   bool isLH = (lastHigh < prevHigh);
   bool isLL = (lastLow < prevLow);
   
   int prevTrend = m_currentTrend;
   
   if(isHH && isHL)
      m_currentTrend = 1;   // 上昇トレンド
   else if(isLH && isLL)
      m_currentTrend = -1;  // 下降トレンド
   
   //--- BOS/CHoCHの検出
   //--- 直近のスイング高値/安値をブレイクしたか
   
   if(m_currentTrend == 1)
   {
      //--- 上昇トレンド中
      if(currentPrice > lastHigh)
      {
         //--- 高値更新 = BOS（上昇継続）
         m_lastSignal = STRUCT_BOS_BULLISH;
         m_lastSignalTime = m_times[0];
      }
      else if(currentPrice < lastLow)
      {
         //--- 安値割れ = CHoCH（下降転換の可能性）
         m_lastSignal = STRUCT_CHOCH_BEARISH;
         m_lastSignalTime = m_times[0];
         m_currentTrend = -1;
      }
   }
   else if(m_currentTrend == -1)
   {
      //--- 下降トレンド中
      if(currentPrice < lastLow)
      {
         //--- 安値更新 = BOS（下降継続）
         m_lastSignal = STRUCT_BOS_BEARISH;
         m_lastSignalTime = m_times[0];
      }
      else if(currentPrice > lastHigh)
      {
         //--- 高値超え = CHoCH（上昇転換の可能性）
         m_lastSignal = STRUCT_CHOCH_BULLISH;
         m_lastSignalTime = m_times[0];
         m_currentTrend = 1;
      }
   }
   else
   {
      //--- トレンド不明の場合、ブレイクでトレンド確定
      if(currentPrice > lastHigh)
      {
         m_lastSignal = STRUCT_BOS_BULLISH;
         m_currentTrend = 1;
      }
      else if(currentPrice < lastLow)
      {
         m_lastSignal = STRUCT_BOS_BEARISH;
         m_currentTrend = -1;
      }
   }
}

//+------------------------------------------------------------------+
//| シグナルの取得                                                    |
//+------------------------------------------------------------------+
int CStructureAnalysis::GetSignal()
{
   //--- シグナルが最新バーで発生したかチェック
   if(m_lastSignalTime != m_times[0]) return 0;
   
   switch(m_lastSignal)
   {
      case STRUCT_BOS_BULLISH:
      case STRUCT_CHOCH_BULLISH:
         return 1;   // Buy
      case STRUCT_BOS_BEARISH:
      case STRUCT_CHOCH_BEARISH:
         return -1;  // Sell
      default:
         return 0;
   }
}

//+------------------------------------------------------------------+
//| 構造ベースのSL価格を取得                                          |
//+------------------------------------------------------------------+
double CStructureAnalysis::GetStructureSL(int direction)
{
   double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
   double buffer = 10 * point;  // バッファ
   
   if(direction > 0)
   {
      //--- Buy：直近のスイング安値の下
      double swingLow = GetLastSwingLow();
      if(swingLow > 0)
         return swingLow - buffer;
   }
   else if(direction < 0)
   {
      //--- Sell：直近のスイング高値の上
      double swingHigh = GetLastSwingHigh();
      if(swingHigh > 0)
         return swingHigh + buffer;
   }
   
   return 0;
}

//+------------------------------------------------------------------+
//| 直近のスイング高値を取得                                          |
//+------------------------------------------------------------------+
double CStructureAnalysis::GetLastSwingHigh()
{
   int count = ArraySize(m_swingHighs);
   if(count > 0)
      return m_swingHighs[count - 1].price;
   return 0;
}

//+------------------------------------------------------------------+
//| 直近のスイング安値を取得                                          |
//+------------------------------------------------------------------+
double CStructureAnalysis::GetLastSwingLow()
{
   int count = ArraySize(m_swingLows);
   if(count > 0)
      return m_swingLows[count - 1].price;
   return 0;
}
//+------------------------------------------------------------------+

