import json
import re
import os
from fastapi import FastAPI, UploadFile, File
from pydantic import BaseModel
from google import genai
from PyPDF2 import PdfReader
from pptx import Presentation
import time


#protects from spam requests 
LAST_CALL = 0


# ------------------ GEMINI SETUP ------------------

API_KEY = os.getenv("GEMINI_API_KEY")
if not API_KEY:
    raise ValueError("GEMINI_API_KEY not set")

client = genai.Client(api_key=API_KEY)

# ------------------ FASTAPI APP ------------------

app = FastAPI(title="Flashcards AI Backend", version="2.0")

# ------------------ MODELS ------------------

class InputText(BaseModel):
    text: str

# ------------------ HELPERS ------------------

def clean_gemini_json(text: str):
    match = re.search(r"\[.*\]", text, re.S)
    if not match:
        raise ValueError("No JSON array found")

    text = match.group(0)
    text = text.replace("'", '"')
    text = re.sub(r",\s*]", "]", text)
    text = re.sub(r",\s*}", "}", text)

    # Fix quotes inside words: FastAPI"s → FastAPI's
    text = re.sub(r'(\w)"(\w)', r"\1'\2", text)
    #text = re.sub(r'([A-Za-z])"([A-Za-z])', r"\1'\2", text)
    # replace quotes inside JSON text blocks
    #text = re.sub(r'(?<![:,\[{])"(?![:,\]}])', "'", text)
    try:
        return json.loads(text)
    except Exception:
        print("Bad JSON from model:\n", text)
        raise




def generate_qna_from_text(text: str):

    global LAST_CALL
    now = time.time()

    if now - LAST_CALL < 3:
        print('ERROR TOO MANY REQUESTS !!!')
        return {"error": "Too many requests"}
    LAST_CALL = now

    
    text = text[:3000] #limit tokens 

    print("Text length:", len(text))
    prompt = f"""
    Read the following text and generate educational questions and answers.

    IMPORTANT RULES:
    - Detect the language automatically.
    - Generate Q&A in the same language.
    - JSON keys must stay in English.
    - Return JSON only.
    - No extra explanations.
    - Output must be valid JSON array.
    - Escape quotes correctly.
    - Keep answers concise summaries.

    Format:
    [
    {{"question": "Question", "answer": "Answer"}}
    ]

    Text:
    {text}
    """



    response = client.models.generate_content(
        model="gemini-2.5-flash",
        contents=prompt
    )

    qna = clean_gemini_json(response.text)

    for qa in qna:
        qa["question"] = qa["question"].strip()
        qa["answer"] = qa["answer"].strip()

    
    print('Generated QandAs',qna)
    return qna

# ------------------ ENDPOINTS ------------------

@app.post("/generate_qna")
def generate_qna(data: InputText):
    print("generate_qna called at", time.time())

    try:
        qna = generate_qna_from_text(data.text)
        return {"qna": qna}
    except Exception as e:
        print('ERROR Catch!!!:',e)
        return {"error": str(e)}



# ------------------ FILE UPLOAD ------------------

@app.post("/generate_from_file")
async def generate_from_file(file: UploadFile = File(...)):
    print("generate_from_file called at", time.time())

    try:
        text = ""

        if file.filename.endswith(".pdf"):
            reader = PdfReader(file.file)
            for page in reader.pages:
                page_text = page.extract_text()
                if page_text:
                    text += page_text

        elif file.filename.endswith(".pptx"):
            prs = Presentation(file.file)
            for slide in prs.slides:
                for shape in slide.shapes:
                    if hasattr(shape, "text"):
                        text += shape.text + "\n"

        else:
            return {"qna": [], "error": "Unsupported file type"}

        if not text.strip():
            return {"qna": [], "error": "No readable text found"}

        #text = text[:3000] #limit tokens consumption 

        qna = generate_qna_from_text(text)
        print("Generated QnA:", qna)
        return {"qna": qna}

    except Exception as e:
        print('ERROR Catch!!!:',e)
        return {"qna": [], "error": str(e)}





