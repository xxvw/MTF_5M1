//+------------------------------------------------------------------+
//|                                              ONNXPredictor.mqh   |
//|                              ONNX モデルによる30分先価格予測      |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//--- ONNX設定
#define ONNX_MODEL_FILE     "models\\price_predictor.onnx"
#define SEQUENCE_LENGTH     12      // 過去12本（1時間分）
#define N_FEATURES          35      // 特徴量数（data_collector.pyと同じ）
#define PREDICTION_BARS     6       // 30分先

//+------------------------------------------------------------------+
//| ONNX予測クラス                                                    |
//+------------------------------------------------------------------+
class CONNXPredictor
{
private:
   long              m_onnxHandle;     // ONNXモデルハンドル
   bool              m_initialized;    // 初期化済みフラグ
   string            m_modelPath;      // モデルパス
   
   //--- スケーラーパラメータ（Python側で計算した値を設定）
   double            m_scalerMean[];
   double            m_scalerScale[];
   
   //--- 入力データバッファ
   float             m_inputData[];
   
   //--- 最新の予測結果
   double            m_lastPrediction;
   datetime          m_lastPredictionTime;

public:
                     CONNXPredictor();
                    ~CONNXPredictor();
   
   bool              Init(string modelPath = ONNX_MODEL_FILE);
   void              Deinit();
   
   //--- 予測
   double            Predict(string symbol, ENUM_TIMEFRAMES tf = PERIOD_M5);
   int               GetPredictedDirection(string symbol, double threshold = 0.5);
   
   //--- ゲッター
   bool              IsInitialized()       { return m_initialized; }
   double            GetLastPrediction()   { return m_lastPrediction; }
   
private:
   bool              LoadModel();
   bool              CalculateFeatures(string symbol, ENUM_TIMEFRAMES tf, double &features[]);
   void              NormalizeFeatures(double &features[]);
   bool              PrepareInput(string symbol, ENUM_TIMEFRAMES tf);
   
   //--- 特徴量計算ヘルパー
   double            GetReturn(double &closes[], int period, int index);
   double            GetVolatility(double &closes[], int period, int index);
   double            GetBodySize(double open, double close);
   double            GetUpperWick(double open, double high, double close);
   double            GetLowerWick(double open, double low, double close);
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CONNXPredictor::CONNXPredictor()
{
   m_onnxHandle = INVALID_HANDLE;
   m_initialized = false;
   m_modelPath = "";
   m_lastPrediction = 0.5;
   m_lastPredictionTime = 0;
   
   ArrayResize(m_scalerMean, N_FEATURES);
   ArrayResize(m_scalerScale, N_FEATURES);
   ArrayResize(m_inputData, SEQUENCE_LENGTH * N_FEATURES);
   
   //--- デフォルトのスケーラー値（mean=0, scale=1）
   ArrayInitialize(m_scalerMean, 0);
   ArrayInitialize(m_scalerScale, 1);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CONNXPredictor::~CONNXPredictor()
{
   Deinit();
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool CONNXPredictor::Init(string modelPath)
{
   m_modelPath = modelPath;
   
   if(!LoadModel())
   {
      Print("ONNXPredictor: Failed to load model");
      return false;
   }
   
   m_initialized = true;
   Print("ONNXPredictor: Initialized successfully");
   return true;
}

//+------------------------------------------------------------------+
//| 終了処理                                                          |
//+------------------------------------------------------------------+
void CONNXPredictor::Deinit()
{
   if(m_onnxHandle != INVALID_HANDLE)
   {
      OnnxRelease(m_onnxHandle);
      m_onnxHandle = INVALID_HANDLE;
   }
   m_initialized = false;
}

//+------------------------------------------------------------------+
//| モデル読み込み                                                    |
//+------------------------------------------------------------------+
bool CONNXPredictor::LoadModel()
{
   //--- ファイル存在確認
   if(!FileIsExist(m_modelPath))
   {
      PrintFormat("ONNXPredictor: Model file not found: %s", m_modelPath);
      return false;
   }
   
   //--- ONNXモデル作成
   m_onnxHandle = OnnxCreate(m_modelPath, ONNX_DEFAULT);
   
   if(m_onnxHandle == INVALID_HANDLE)
   {
      PrintFormat("ONNXPredictor: Failed to create ONNX model. Error: %d", GetLastError());
      return false;
   }
   
   //--- 入力形状を設定
   long inputShape[] = {1, SEQUENCE_LENGTH, N_FEATURES};
   if(!OnnxSetInputShape(m_onnxHandle, 0, inputShape))
   {
      PrintFormat("ONNXPredictor: Failed to set input shape. Error: %d", GetLastError());
      OnnxRelease(m_onnxHandle);
      m_onnxHandle = INVALID_HANDLE;
      return false;
   }
   
   //--- 出力形状を設定
   long outputShape[] = {1, 1};
   if(!OnnxSetOutputShape(m_onnxHandle, 0, outputShape))
   {
      PrintFormat("ONNXPredictor: Failed to set output shape. Error: %d", GetLastError());
      OnnxRelease(m_onnxHandle);
      m_onnxHandle = INVALID_HANDLE;
      return false;
   }
   
   PrintFormat("ONNXPredictor: Model loaded successfully");
   return true;
}

//+------------------------------------------------------------------+
//| 予測実行                                                          |
//+------------------------------------------------------------------+
double CONNXPredictor::Predict(string symbol, ENUM_TIMEFRAMES tf)
{
   if(!m_initialized || m_onnxHandle == INVALID_HANDLE)
   {
      return 0.5;  // 中立
   }
   
   //--- 入力データ準備
   if(!PrepareInput(symbol, tf))
   {
      return m_lastPrediction;
   }
   
   //--- 推論実行
   float output[];
   ArrayResize(output, 1);
   
   if(!OnnxRun(m_onnxHandle, ONNX_NO_CONVERSION, m_inputData, output))
   {
      PrintFormat("ONNXPredictor: Inference failed. Error: %d", GetLastError());
      return m_lastPrediction;
   }
   
   //--- 結果を保存
   m_lastPrediction = output[0];
   m_lastPredictionTime = TimeCurrent();
   
   return m_lastPrediction;
}

//+------------------------------------------------------------------+
//| 予測方向を取得                                                    |
//+------------------------------------------------------------------+
int CONNXPredictor::GetPredictedDirection(string symbol, double threshold)
{
   double prediction = Predict(symbol, PERIOD_M5);
   
   if(prediction > 0.5 + threshold / 2)
      return 1;   // 上昇予測
   else if(prediction < 0.5 - threshold / 2)
      return -1;  // 下降予測
   else
      return 0;   // 中立
}

//+------------------------------------------------------------------+
//| 入力データの準備                                                  |
//+------------------------------------------------------------------+
bool CONNXPredictor::PrepareInput(string symbol, ENUM_TIMEFRAMES tf)
{
   int barsNeeded = SEQUENCE_LENGTH + 30;  // 余裕を持って取得
   
   //--- 価格データ取得
   double opens[], highs[], lows[], closes[];
   long volumes[];
   datetime times[];
   
   ArraySetAsSeries(opens, true);
   ArraySetAsSeries(highs, true);
   ArraySetAsSeries(lows, true);
   ArraySetAsSeries(closes, true);
   ArraySetAsSeries(volumes, true);
   ArraySetAsSeries(times, true);
   
   if(CopyOpen(symbol, tf, 0, barsNeeded, opens) < barsNeeded) return false;
   if(CopyHigh(symbol, tf, 0, barsNeeded, highs) < barsNeeded) return false;
   if(CopyLow(symbol, tf, 0, barsNeeded, lows) < barsNeeded) return false;
   if(CopyClose(symbol, tf, 0, barsNeeded, closes) < barsNeeded) return false;
   if(CopyTickVolume(symbol, tf, 0, barsNeeded, volumes) < barsNeeded) return false;
   if(CopyTime(symbol, tf, 0, barsNeeded, times) < barsNeeded) return false;
   
   //--- 各バーの特徴量を計算
   int inputIdx = 0;
   
   for(int seq = SEQUENCE_LENGTH - 1; seq >= 0; seq--)
   {
      int i = seq;  // 現在のバーインデックス
      
      //--- 特徴量計算
      double features[N_FEATURES];
      int fIdx = 0;
      
      // リターン
      features[fIdx++] = GetReturn(closes, 1, i);
      features[fIdx++] = GetReturn(closes, 3, i);
      features[fIdx++] = GetReturn(closes, 6, i);
      features[fIdx++] = GetReturn(closes, 12, i);
      
      // ボラティリティ
      features[fIdx++] = GetVolatility(closes, 6, i);
      features[fIdx++] = GetVolatility(closes, 12, i);
      features[fIdx++] = GetVolatility(closes, 24, i);
      
      // ローソク足パターン
      features[fIdx++] = GetBodySize(opens[i], closes[i]);
      features[fIdx++] = (closes[i] > opens[i]) ? 1.0 : -1.0;  // body_direction
      features[fIdx++] = GetUpperWick(opens[i], highs[i], closes[i]);
      features[fIdx++] = GetLowerWick(opens[i], lows[i], closes[i]);
      
      // レンジ
      double range = (highs[i] - lows[i]) / opens[i];
      features[fIdx++] = range;
      
      // レンジMA比率
      double rangeSum = 0;
      for(int j = 0; j < 12 && (i + j) < barsNeeded; j++)
      {
         rangeSum += (highs[i+j] - lows[i+j]) / opens[i+j];
      }
      double rangeMA = rangeSum / 12.0;
      features[fIdx++] = (rangeMA > 0) ? range / rangeMA : 1.0;
      
      // 高値・安値からの距離
      double high6 = highs[ArrayMaximum(highs, i, 6)];
      double low6 = lows[ArrayMinimum(lows, i, 6)];
      double high12 = highs[ArrayMaximum(highs, i, 12)];
      double low12 = lows[ArrayMinimum(lows, i, 12)];
      
      features[fIdx++] = (high6 - closes[i]) / closes[i];
      features[fIdx++] = (closes[i] - low6) / closes[i];
      features[fIdx++] = (high12 - closes[i]) / closes[i];
      features[fIdx++] = (closes[i] - low12) / closes[i];
      
      // 高値/安値更新
      features[fIdx++] = (highs[i] >= high6) ? 1.0 : 0.0;
      features[fIdx++] = (lows[i] <= low6) ? 1.0 : 0.0;
      
      // 価格位置
      double high24 = highs[ArrayMaximum(highs, i, 24)];
      double low24 = lows[ArrayMinimum(lows, i, 24)];
      features[fIdx++] = (high24 - low24 > 0) ? (closes[i] - low24) / (high24 - low24) : 0.5;
      
      // モメンタム
      features[fIdx++] = (i + 6 < barsNeeded) ? closes[i] - closes[i + 6] : 0;
      features[fIdx++] = (i + 12 < barsNeeded) ? closes[i] - closes[i + 12] : 0;
      
      // 加速度
      double mom1 = (i + 6 < barsNeeded) ? closes[i] - closes[i + 6] : 0;
      double mom2 = (i + 12 < barsNeeded) ? closes[i + 6] - closes[i + 12] : 0;
      features[fIdx++] = mom1 - mom2;
      
      // ボリューム
      double volSum = 0;
      for(int j = 0; j < 12 && (i + j) < barsNeeded; j++)
      {
         volSum += (double)volumes[i + j];
      }
      double volMA = volSum / 12.0;
      features[fIdx++] = (volMA > 0) ? volumes[i] / volMA : 1.0;
      
      double volSum6 = 0, volSum12 = 0;
      for(int j = 0; j < 6 && (i + j) < barsNeeded; j++) volSum6 += (double)volumes[i + j];
      for(int j = 0; j < 12 && (i + j) < barsNeeded; j++) volSum12 += (double)volumes[i + j];
      features[fIdx++] = (volSum12 > 0) ? (volSum6 / 6.0) / (volSum12 / 12.0) : 1.0;
      
      // 時間特徴量
      MqlDateTime dt;
      TimeToStruct(times[i], dt);
      
      features[fIdx++] = (dt.hour >= 8 && dt.hour <= 16) ? 1.0 : 0.0;   // is_london
      features[fIdx++] = (dt.hour >= 13 && dt.hour <= 21) ? 1.0 : 0.0;  // is_ny
      features[fIdx++] = (dt.hour >= 13 && dt.hour <= 16) ? 1.0 : 0.0;  // is_overlap
      
      features[fIdx++] = MathSin(2 * M_PI * dt.hour / 24.0);   // hour_sin
      features[fIdx++] = MathCos(2 * M_PI * dt.hour / 24.0);   // hour_cos
      features[fIdx++] = MathSin(2 * M_PI * dt.day_of_week / 7.0);  // dow_sin
      features[fIdx++] = MathCos(2 * M_PI * dt.day_of_week / 7.0);  // dow_cos
      
      //--- 正規化
      for(int f = 0; f < N_FEATURES; f++)
      {
         if(m_scalerScale[f] != 0)
            features[f] = (features[f] - m_scalerMean[f]) / m_scalerScale[f];
      }
      
      //--- 入力配列にコピー
      for(int f = 0; f < N_FEATURES; f++)
      {
         m_inputData[inputIdx++] = (float)features[f];
      }
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| リターン計算                                                      |
//+------------------------------------------------------------------+
double CONNXPredictor::GetReturn(double &closes[], int period, int index)
{
   int prevIndex = index + period;
   if(prevIndex >= ArraySize(closes) || closes[prevIndex] == 0)
      return 0;
   
   return (closes[index] - closes[prevIndex]) / closes[prevIndex];
}

//+------------------------------------------------------------------+
//| ボラティリティ計算                                                |
//+------------------------------------------------------------------+
double CONNXPredictor::GetVolatility(double &closes[], int period, int index)
{
   if(index + period >= ArraySize(closes))
      return 0;
   
   double sum = 0, sumSq = 0;
   for(int i = 0; i < period; i++)
   {
      sum += closes[index + i];
   }
   double mean = sum / period;
   
   for(int i = 0; i < period; i++)
   {
      sumSq += MathPow(closes[index + i] - mean, 2);
   }
   
   double stdDev = MathSqrt(sumSq / period);
   return (mean > 0) ? stdDev / mean : 0;
}

//+------------------------------------------------------------------+
//| ボディサイズ計算                                                  |
//+------------------------------------------------------------------+
double CONNXPredictor::GetBodySize(double open, double close)
{
   return (open > 0) ? MathAbs(close - open) / open : 0;
}

//+------------------------------------------------------------------+
//| 上ヒゲ計算                                                        |
//+------------------------------------------------------------------+
double CONNXPredictor::GetUpperWick(double open, double high, double close)
{
   double maxOC = MathMax(open, close);
   return (open > 0) ? (high - maxOC) / open : 0;
}

//+------------------------------------------------------------------+
//| 下ヒゲ計算                                                        |
//+------------------------------------------------------------------+
double CONNXPredictor::GetLowerWick(double open, double low, double close)
{
   double minOC = MathMin(open, close);
   return (open > 0) ? (minOC - low) / open : 0;
}
//+------------------------------------------------------------------+

