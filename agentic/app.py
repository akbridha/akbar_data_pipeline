import os

import ollama
import streamlit as st


st.set_page_config(page_title="Akbar", page_icon="📊")
st.title("zuper ADMO ")
st.caption("Fully Local AI Analitic Agent, tidak ada data keluar dari komputer.")

question = st.text_area(
    "Pertanyaan :",
    value="Jelaskan bagaimana Anda cara menghitung Deviasi.",
)

if st.button("Kirim", type="primary"):
    if not question.strip():
        st.warning("Masukkan pertanyaan terlebih dahulu.")
    else:
        ollama_host = os.getenv("OLLAMA_HOST", "http://localhost:11434")
        client = ollama.Client(host=ollama_host)

        with st.spinner("Memproses dengan Ollama..."):
            try:
                response = client.chat(
                    model="qwen3:1.7b",
                    messages=[{"role": "user", "content": question}],
                )
                st.write(response["message"]["content"])
            except Exception as error:
                st.error(
                    "Tidak dapat terhubung ke Ollama. Pastikan Ollama sedang berjalan "
                    f"di {ollama_host}. Detail: {error}"
                )
