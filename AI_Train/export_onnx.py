"""
訓練済みモデルをONNX形式にエクスポート（PyTorch版）
MT5で使用可能な形式に変換
"""

import os
import numpy as np
import torch
import torch.nn as nn
import onnx
import onnxruntime as ort
import pickle


class PriceDirectionLSTM(nn.Module):
    """
    価格方向予測用LSTMモデル（model_trainer.pyと同じ定義）
    訓練時はBCEWithLogitsLoss使用のためSigmoidなし（logits出力）
    """
    def __init__(self, input_size: int, hidden_size: int = 64, 
                 num_layers: int = 2, dropout: float = 0.3):
        super(PriceDirectionLSTM, self).__init__()
        
        self.hidden_size = hidden_size
        self.num_layers = num_layers
        
        self.lstm = nn.LSTM(
            input_size=input_size,
            hidden_size=hidden_size,
            num_layers=num_layers,
            batch_first=True,
            dropout=dropout if num_layers > 1 else 0
        )
        
        self.fc = nn.Sequential(
            nn.Linear(hidden_size, 32),
            nn.ReLU(),
            nn.Dropout(dropout),
            nn.Linear(32, 1)
            # Sigmoid removed for BCEWithLogitsLoss compatibility
        )
    
    def forward(self, x):
        lstm_out, _ = self.lstm(x)
        last_output = lstm_out[:, -1, :]
        out = self.fc(last_output)
        return out


class PriceDirectionLSTMWithSigmoid(nn.Module):
    """
    ONNX出力用ラッパー（Sigmoid付き）
    MT5で直接確率値を得るため
    """
    def __init__(self, base_model: PriceDirectionLSTM):
        super(PriceDirectionLSTMWithSigmoid, self).__init__()
        self.base_model = base_model
        self.sigmoid = nn.Sigmoid()
    
    def forward(self, x):
        logits = self.base_model(x)
        return self.sigmoid(logits)


def load_model(model_path: str, config: dict) -> nn.Module:
    """訓練済みモデルを読み込み"""
    model = PriceDirectionLSTM(
        input_size=config['n_features'],
        hidden_size=config['hidden_size'],
        num_layers=config['num_layers'],
        dropout=config['dropout_rate']
    )
    
    model.load_state_dict(torch.load(model_path, weights_only=True, map_location='cpu'))
    model.eval()
    
    print(f"Model loaded from {model_path}")
    return model


def convert_to_onnx(model: nn.Module, 
                    output_path: str,
                    sequence_length: int,
                    n_features: int) -> str:
    """
    PyTorchモデルをONNXに変換
    ONNX出力にはSigmoidを含める（MT5で直接確率値として使用可能）
    """
    model.eval()
    
    # Sigmoidラッパーでラップ
    export_model = PriceDirectionLSTMWithSigmoid(model)
    export_model.eval()
    
    # ダミー入力
    dummy_input = torch.randn(1, sequence_length, n_features)
    
    # ONNX変換
    print("Converting to ONNX (with Sigmoid layer)...")
    torch.onnx.export(
        export_model,
        dummy_input,
        output_path,
        export_params=True,
        opset_version=13,
        do_constant_folding=True,
        input_names=['input'],
        output_names=['output'],
        dynamic_axes={
            'input': {0: 'batch_size'},
            'output': {0: 'batch_size'}
        }
    )
    
    print(f"ONNX model saved to {output_path}")
    return output_path


def verify_onnx_model(onnx_path: str, 
                      pytorch_model: nn.Module,
                      sequence_length: int,
                      n_features: int) -> bool:
    """
    ONNXモデルとPyTorchモデルの出力を比較して検証
    """
    print("\nVerifying ONNX model...")
    
    # ONNXモデル読み込み・検証
    onnx_model = onnx.load(onnx_path)
    onnx.checker.check_model(onnx_model)
    print("ONNX model is valid")
    
    # ONNX Runtimeセッション
    session = ort.InferenceSession(onnx_path)
    
    # 入力情報
    input_name = session.get_inputs()[0].name
    output_name = session.get_outputs()[0].name
    
    print(f"Input name: {input_name}, shape: {session.get_inputs()[0].shape}")
    print(f"Output name: {output_name}, shape: {session.get_outputs()[0].shape}")
    
    # テスト入力
    test_input = np.random.randn(1, sequence_length, n_features).astype(np.float32)
    
    # PyTorch予測（Sigmoidを適用）
    pytorch_model.eval()
    with torch.no_grad():
        logits = pytorch_model(torch.FloatTensor(test_input))
        pytorch_output = torch.sigmoid(logits).numpy()
    
    # ONNX予測
    onnx_output = session.run([output_name], {input_name: test_input})[0]
    
    # 比較
    diff = np.abs(pytorch_output - onnx_output).max()
    print(f"Max difference between PyTorch and ONNX outputs: {diff:.6f}")
    
    if diff < 1e-5:
        print("✓ Verification passed! Outputs match.")
        return True
    else:
        print("✗ Verification failed! Outputs differ significantly.")
        return False


def create_mt5_header_file(scaler_mean_path: str,
                           scaler_scale_path: str,
                           config_path: str,
                           output_dir: str):
    """
    MT5で使用するためのヘッダー情報を生成
    """
    # スケーラーパラメータ読み込み
    scaler_mean = np.load(scaler_mean_path)
    scaler_scale = np.load(scaler_scale_path)
    
    # 設定読み込み
    with open(config_path, 'rb') as f:
        config = pickle.load(f)
    
    # MQL5形式で出力
    header_content = f"""//+------------------------------------------------------------------+
//|                                        ONNX Model Configuration   |
//|                              Auto-generated - Do not edit          |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property version   "1.00"

//--- モデル設定
#define ONNX_MODEL_PATH     "models\\\\price_predictor.onnx"
#define SEQUENCE_LENGTH     {config['sequence_length']}
#define N_FEATURES          {config['n_features']}
#define PREDICTION_BARS     {config['prediction_bars']}

//--- スケーラーパラメータ（特徴量数: {len(scaler_mean)}）
double SCALER_MEAN[{len(scaler_mean)}] = {{
"""
    
    # Meanを追加
    for i, val in enumerate(scaler_mean):
        if i > 0:
            header_content += ","
        if i % 5 == 0:
            header_content += "\n   "
        header_content += f"{val:.10f}"
    
    header_content += f"""
}};

double SCALER_SCALE[{len(scaler_scale)}] = {{
"""
    
    # Scaleを追加
    for i, val in enumerate(scaler_scale):
        if i > 0:
            header_content += ","
        if i % 5 == 0:
            header_content += "\n   "
        header_content += f"{val:.10f}"
    
    header_content += """
};
//+------------------------------------------------------------------+
"""
    
    # 保存
    output_path = os.path.join(output_dir, "ONNXConfig.mqh")
    with open(output_path, 'w') as f:
        f.write(header_content)
    
    print(f"MQL5 header saved to {output_path}")
    
    return output_path


def main():
    """メイン処理"""
    models_dir = "models"
    pytorch_model_path = os.path.join(models_dir, "best_model.pt")
    config_path = os.path.join(models_dir, "model_config.pkl")
    onnx_output_path = os.path.join(models_dir, "price_predictor.onnx")
    
    # 設定読み込み
    if not os.path.exists(config_path):
        print(f"Config not found. Run model_trainer.py first.")
        return
    
    with open(config_path, 'rb') as f:
        config = pickle.load(f)
    
    print(f"Config: {config}")
    
    # モデル存在確認
    if not os.path.exists(pytorch_model_path):
        pytorch_model_path = os.path.join(models_dir, "final_model.pt")
        if not os.path.exists(pytorch_model_path):
            print(f"Model not found. Run model_trainer.py first.")
            return
    
    # モデル読み込み
    model = load_model(pytorch_model_path, config)
    
    # ONNX変換
    convert_to_onnx(
        model, 
        onnx_output_path, 
        config['sequence_length'],
        config['n_features']
    )
    
    # 検証
    verify_onnx_model(
        onnx_output_path, 
        model, 
        config['sequence_length'],
        config['n_features']
    )
    
    # MT5用ヘッダーファイル生成
    scaler_mean_path = os.path.join(models_dir, "scaler_mean.npy")
    scaler_scale_path = os.path.join(models_dir, "scaler_scale.npy")
    
    if os.path.exists(scaler_mean_path):
        # MQL5のIncludeフォルダに出力
        mql5_include_dir = "../Include/MultiCurrency_5M_MTF"
        os.makedirs(mql5_include_dir, exist_ok=True)
        
        create_mt5_header_file(
            scaler_mean_path,
            scaler_scale_path,
            config_path,
            mql5_include_dir
        )
        
        # ONNXモデルもMQL5フォルダにコピー
        import shutil
        mql5_models_dir = "../Files/models"
        os.makedirs(mql5_models_dir, exist_ok=True)
        shutil.copy(onnx_output_path, os.path.join(mql5_models_dir, "price_predictor.onnx"))
        print(f"ONNX model copied to {mql5_models_dir}/")
    
    print("\nONNX export completed!")
    print("Next steps:")
    print("1. The ONNX model has been copied to MQL5/Files/models/")
    print("2. Enable ONNX prediction in the EA settings")


if __name__ == "__main__":
    main()
