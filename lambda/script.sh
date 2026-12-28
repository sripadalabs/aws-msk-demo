cd lambda
mkdir -p package
python3 -m pip install -r src/requirements.txt -t package
cp src/*.py package/
cd package && zip -r ../lambda.zip .