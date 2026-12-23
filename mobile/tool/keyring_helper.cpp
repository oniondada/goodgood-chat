#ifndef __linux__
#error This test helper is for an isolated Linux session only
#endif
#include "recovery.h"
#include <iostream>
#include <iterator>

int main(int argc, char** argv) {
  if (argc != 3) return 1;
  recovery::Bytes data;
  std::string method(argv[1]);
  if (method == "write") {
    std::istreambuf_iterator<char> start(std::cin), end;
    data.assign(start, end);
  }
  if (!recovery::Access(method, argv[2], data)) return 1;
  if (method == "read" && !data.empty()) {
    std::cout.write(reinterpret_cast<const char*>(data.data()), data.size());
  }
  return 0;
}
