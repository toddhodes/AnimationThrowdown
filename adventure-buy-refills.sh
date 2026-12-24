
user_id=`grep user_id ~/.at_creds | cut -d= -f2`
password_hash=`grep password_hash ~/.at_creds | cut -d= -f2`
mkdir -p o

case "$1" in
"") quantity=30 ;;
*) quantity=$1 ;;
esac

echo -n "+10 energy remaining: " 
curl -s 'https://cb-live.synapsegames.com/api.php?message=useItem&user_id='$user_id --data \
	'password='$password_hash'&quantity='$quantity'&item_id=1003' \
    | jq . | tee o/buy-avd-refills | jq .user_items.\"1003\".number
