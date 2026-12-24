
user_id=`grep user_id ~/.at_creds | cut -d= -f2`
password_hash=`grep password_hash ~/.at_creds | cut -d= -f2`
mkdir -p o

case "$1" in
"") count=10 ;;
*) count=$1 ;;
esac

if [ -f o/vars ]; then
  source o/vars
else
  echo "ERROR: run make first, we need the card definitions"
  exit
fi

for i in `seq 1 $count`
do
  curl -s 'https://cb-live.synapsegames.com/api.php?message=buyStoreItem&user_id='$user_id \
    --data 'password='$password_hash'&cost_type=2&item_id=66&quantity=1&expected_cost=50000' | jq . | tee o/50k | jq .new_units[].unit_id

  if [ `cat o/50k | jq .result` == "false" ] 
  then
    cat o/50k | jq .result_message[0]
  else 
    unit_id=`cat o/50k | jq .new_units[].unit_id`
    unit_id=`echo $unit_id | tr -d \"`
    key=unit_${unit_id}
    unit="${!key}"
    echo got $unit_id: $unit
  fi
  sleep 4

done
