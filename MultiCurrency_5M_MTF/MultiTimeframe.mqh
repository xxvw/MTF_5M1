//+------------------------------------------------------------------+
//|                                              MultiTimeframe.mqh  |
//|                              マルチタイムフレーム分析ユーティリティ|
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//+------------------------------------------------------------------+
//| タイムフレーム情報構造体                                          |
//+------------------------------------------------------------------+
struct TimeframeData
{
   ENUM_TIMEFRAMES   timeframe;      // タイムフレーム
   int               trend;          // トレンド方向（1=上昇, -1=下降, 0=レンジ）
   double            lastSwingHigh;  // 直近スイング高値
   double            lastSwingLow;   // 直近スイング安値
   double            prevSwingHigh;  // 前回スイング高値
   double            prevSwingLow;   // 前回スイング安値
   bool              isHH;           // Higher High
   bool              isHL;           // Higher Low
   bool              isLH;           // Lower High
   bool              isLL;           // Lower Low
};

//+------------------------------------------------------------------+
//| マルチタイムフレーム分析クラス                                    |
//+------------------------------------------------------------------+
class CMultiTimeframe
{
private:
   string            m_symbol;        // シンボル
   ENUM_TIMEFRAMES   m_tf1;           // タイムフレーム1
   ENUM_TIMEFRAMES   m_tf2;           // タイムフレーム2
   ENUM_TIMEFRAMES   m_tf3;           // タイムフレーム3
   int               m_swingLookback; // スイング検出期間
   
   //--- 各タイムフレームのデータ
   TimeframeData     m_tfData[3];
   
   //--- 総合バイアス
   int               m_trendBias;     // 総合トレンドバイアス

public:
                     CMultiTimeframe(string symbol, ENUM_TIMEFRAMES tf1, ENUM_TIMEFRAMES tf2, ENUM_TIMEFRAMES tf3, int swingLookback = 10);
                    ~CMultiTimeframe();
   
   bool              Init();
   void              Update();
   int               GetTrend(ENUM_TIMEFRAMES tf);
   int               GetTrendBias()   { return m_trendBias; }
   bool              IsAllAligned(int direction);
   string            GetTrendString(ENUM_TIMEFRAMES tf);
   
private:
   void              AnalyzeTimeframe(int index, ENUM_TIMEFRAMES tf);
   void              DetectSwingPoints(ENUM_TIMEFRAMES tf, double &swingHighs[], double &swingLows[]);
   bool              IsSwingHigh(double &highs[], int index, int lookback);
   bool              IsSwingLow(double &lows[], int index, int lookback);
   void              CalculateTrendBias();
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CMultiTimeframe::CMultiTimeframe(string symbol, ENUM_TIMEFRAMES tf1, ENUM_TIMEFRAMES tf2, ENUM_TIMEFRAMES tf3, int swingLookback)
{
   m_symbol = symbol;
   m_tf1 = tf1;
   m_tf2 = tf2;
   m_tf3 = tf3;
   m_swingLookback = swingLookback;
   m_trendBias = 0;
   
   //--- タイムフレームを設定
   m_tfData[0].timeframe = tf1;
   m_tfData[1].timeframe = tf2;
   m_tfData[2].timeframe = tf3;
   
   for(int i = 0; i < 3; i++)
   {
      m_tfData[i].trend = 0;
      m_tfData[i].lastSwingHigh = 0;
      m_tfData[i].lastSwingLow = 0;
      m_tfData[i].prevSwingHigh = 0;
      m_tfData[i].prevSwingLow = 0;
      m_tfData[i].isHH = false;
      m_tfData[i].isHL = false;
      m_tfData[i].isLH = false;
      m_tfData[i].isLL = false;
   }
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CMultiTimeframe::~CMultiTimeframe()
{
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool CMultiTimeframe::Init()
{
   if(!SymbolSelect(m_symbol, true))
   {
      PrintFormat("MultiTimeframe: Symbol %s not found", m_symbol);
      return false;
   }
   
   Update();
   return true;
}

//+------------------------------------------------------------------+
//| 更新                                                              |
//+------------------------------------------------------------------+
void CMultiTimeframe::Update()
{
   //--- 各タイムフレームを分析
   for(int i = 0; i < 3; i++)
   {
      AnalyzeTimeframe(i, m_tfData[i].timeframe);
   }
   
   //--- 総合バイアスを計算
   CalculateTrendBias();
}

//+------------------------------------------------------------------+
//| タイムフレームの分析                                              |
//+------------------------------------------------------------------+
void CMultiTimeframe::AnalyzeTimeframe(int index, ENUM_TIMEFRAMES tf)
{
   //--- スイングポイントを検出
   double swingHighs[];
   double swingLows[];
   
   DetectSwingPoints(tf, swingHighs, swingLows);
   
   int highCount = ArraySize(swingHighs);
   int lowCount = ArraySize(swingLows);
   
   if(highCount < 2 || lowCount < 2) return;
   
   //--- 直近と前回のスイングを保存
   m_tfData[index].lastSwingHigh = swingHighs[0];
   m_tfData[index].prevSwingHigh = swingHighs[1];
   m_tfData[index].lastSwingLow = swingLows[0];
   m_tfData[index].prevSwingLow = swingLows[1];
   
   //--- HH/HL/LH/LLの判定
   m_tfData[index].isHH = (m_tfData[index].lastSwingHigh > m_tfData[index].prevSwingHigh);
   m_tfData[index].isHL = (m_tfData[index].lastSwingLow > m_tfData[index].prevSwingLow);
   m_tfData[index].isLH = (m_tfData[index].lastSwingHigh < m_tfData[index].prevSwingHigh);
   m_tfData[index].isLL = (m_tfData[index].lastSwingLow < m_tfData[index].prevSwingLow);
   
   //--- トレンド判定
   if(m_tfData[index].isHH && m_tfData[index].isHL)
      m_tfData[index].trend = 1;   // 上昇トレンド
   else if(m_tfData[index].isLH && m_tfData[index].isLL)
      m_tfData[index].trend = -1;  // 下降トレンド
   else
      m_tfData[index].trend = 0;   // レンジ/不明
}

//+------------------------------------------------------------------+
//| スイングポイントの検出                                            |
//+------------------------------------------------------------------+
void CMultiTimeframe::DetectSwingPoints(ENUM_TIMEFRAMES tf, double &swingHighs[], double &swingLows[])
{
   ArrayResize(swingHighs, 0);
   ArrayResize(swingLows, 0);
   
   double highs[], lows[];
   ArraySetAsSeries(highs, true);
   ArraySetAsSeries(lows, true);
   
   int barsNeeded = m_swingLookback * 10;
   
   if(CopyHigh(m_symbol, tf, 0, barsNeeded, highs) < barsNeeded) return;
   if(CopyLow(m_symbol, tf, 0, barsNeeded, lows) < barsNeeded) return;
   
   //--- スイングポイントを検出（新しい順に最大5つ）
   int maxSwings = 5;
   
   for(int i = m_swingLookback; i < barsNeeded - m_swingLookback && ArraySize(swingHighs) < maxSwings; i++)
   {
      if(IsSwingHigh(highs, i, m_swingLookback))
      {
         int size = ArraySize(swingHighs);
         ArrayResize(swingHighs, size + 1);
         swingHighs[size] = highs[i];
      }
   }
   
   for(int i = m_swingLookback; i < barsNeeded - m_swingLookback && ArraySize(swingLows) < maxSwings; i++)
   {
      if(IsSwingLow(lows, i, m_swingLookback))
      {
         int size = ArraySize(swingLows);
         ArrayResize(swingLows, size + 1);
         swingLows[size] = lows[i];
      }
   }
}

//+------------------------------------------------------------------+
//| スイング高値の判定                                                |
//+------------------------------------------------------------------+
bool CMultiTimeframe::IsSwingHigh(double &highs[], int index, int lookback)
{
   double currentHigh = highs[index];
   
   for(int i = 1; i <= lookback; i++)
   {
      if(highs[index + i] >= currentHigh) return false;
      if(index - i >= 0 && highs[index - i] >= currentHigh) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| スイング安値の判定                                                |
//+------------------------------------------------------------------+
bool CMultiTimeframe::IsSwingLow(double &lows[], int index, int lookback)
{
   double currentLow = lows[index];
   
   for(int i = 1; i <= lookback; i++)
   {
      if(lows[index + i] <= currentLow) return false;
      if(index - i >= 0 && lows[index - i] <= currentLow) return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| 総合トレンドバイアスの計算                                        |
//+------------------------------------------------------------------+
void CMultiTimeframe::CalculateTrendBias()
{
   int bullCount = 0;
   int bearCount = 0;
   
   for(int i = 0; i < 3; i++)
   {
      if(m_tfData[i].trend > 0) bullCount++;
      else if(m_tfData[i].trend < 0) bearCount++;
   }
   
   //--- 2つ以上のタイムフレームが一致している場合にバイアスを設定
   if(bullCount >= 2)
      m_trendBias = 1;
   else if(bearCount >= 2)
      m_trendBias = -1;
   else
      m_trendBias = 0;
}

//+------------------------------------------------------------------+
//| 指定タイムフレームのトレンドを取得                                |
//+------------------------------------------------------------------+
int CMultiTimeframe::GetTrend(ENUM_TIMEFRAMES tf)
{
   for(int i = 0; i < 3; i++)
   {
      if(m_tfData[i].timeframe == tf)
         return m_tfData[i].trend;
   }
   return 0;
}

//+------------------------------------------------------------------+
//| すべてのタイムフレームが同じ方向かどうか                          |
//+------------------------------------------------------------------+
bool CMultiTimeframe::IsAllAligned(int direction)
{
   for(int i = 0; i < 3; i++)
   {
      if(m_tfData[i].trend != direction)
         return false;
   }
   return true;
}

//+------------------------------------------------------------------+
//| トレンド文字列を取得                                              |
//+------------------------------------------------------------------+
string CMultiTimeframe::GetTrendString(ENUM_TIMEFRAMES tf)
{
   int trend = GetTrend(tf);
   
   if(trend > 0) return "↑";
   else if(trend < 0) return "↓";
   else return "→";
}
//+------------------------------------------------------------------+

