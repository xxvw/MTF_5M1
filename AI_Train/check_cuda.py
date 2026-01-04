import torch

print("=" * 50)
print("PyTorch CUDA Check")
print("=" * 50)
print(f"PyTorch version: {torch.__version__}")
print(f"CUDA available: {torch.cuda.is_available()}")
print(f"CUDA version (build): {torch.version.cuda}")

if torch.cuda.is_available():
    print(f"GPU count: {torch.cuda.device_count()}")
    print(f"GPU name: {torch.cuda.get_device_name(0)}")
    print(f"GPU memory: {torch.cuda.get_device_properties(0).total_memory / 1024**3:.2f} GB")
else:
    print("\nCUDA is NOT available!")
    print("Possible reasons:")
    print("  1. PyTorch CPU version installed")
    print("  2. NVIDIA driver not installed")
    print("  3. CUDA toolkit not compatible")

