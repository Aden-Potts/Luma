document.getElementById("close").onclick = () => Luma.close();

// Draw one row per item whenever the "items" value changes.
const list = document.getElementById("items");
Luma.watch("items", items => {
  list.textContent = "";
  for (const item of items || []) {
    const row = document.createElement("li");
    const name = document.createElement("span");
    const price = document.createElement("span");
    const buy = document.createElement("button");
    name.className = "lu-grow";
    name.textContent = item.name;           // textContent is safe for player text
    price.className = "price lu-dim";
    price.textContent = "$" + item.price;
    buy.className = "lu-button";
    buy.textContent = "Buy";
    buy.onclick = () => Luma.emit("buy", {id: item.id});
    row.append(name, price, buy);
    list.appendChild(row);
  }
});
