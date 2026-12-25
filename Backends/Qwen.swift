extension MLXBackend {
    static let qwen = MLXBackend(id:"qwen",title:"Qwen3-TTS",directory:"Runtime/model",
        voices:["Ryan","Vivian","Aiden","Serena","Uncle Fu","Sohee","Eric","Ono Anna","Dylan"],
        modelType:"qwen3_tts",worker:"Qwen",
        required:["vocab.json","merges.txt","speech_tokenizer/config.json","model.safetensors","speech_tokenizer/model.safetensors"],
        notice:"CustomVoice · Uses a local MLX environment.",
        summary:"Expressive presets · 8-bit · 3.1 GB",repository:"Qwen3-TTS-12Hz-1.7B-CustomVoice-8bit")
}
